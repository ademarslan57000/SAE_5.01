import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:camera/camera.dart';
import '../../modele/decision.dart';
import '../../modele/equipement.dart';
import '../../modele/detection.dart';
import '../../service/decision_service.dart';
import '../../service/historique_service.dart';
import '../../service/auth_service.dart';
import '../../service/tflite_service.dart';
import '../../service/scanner_qualite_service.dart';
import '../accueil.dart';
import '../historique/historique.dart';
import 'detection_overlay.dart';
import 'resultat_scan.dart';
import 'widgets_scan.dart';

class ScanScreen extends StatefulWidget {
  final List<CameraDescription>? cameras;
  final List<Equipement> equipementsRequis;

  //faux quand l'écran n'est pas visible (autre onglet) : la caméra n'est alors pas analysée
  final bool actif;

  const ScanScreen({
    super.key,
    this.cameras,
    required this.equipementsRequis,
    this.actif = true,
  });

  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> with WidgetsBindingObserver {
  CameraController? _controller;
  List<CameraDescription> _cameras = [];
  int _camIndex = 0;
  bool _isReady = false;
  bool _isSaving = false;
  bool _appAuPremierPlan = true;
  String? _error;

  final TfliteService _tfliteService = TfliteService();
  bool _isDetecting = false;
  double _realFps = 0.0;

  List<Detection> _detections = [];
  DiagnosticScan _diagnostic = const DiagnosticScan(erreur: TypeErreurScan.aucune);

  final _stabilisateur = StabilisateurDecision(maxFrames: 5, minConfirmations: 3);

  //dernière décision stabilisée : mise à jour une seule fois par image analysée
  //(et non à chaque reconstruction de l'écran).
  ResultatDecision? _decision;

  bool get _estAdmin => AuthService.utilisateurCourant?.role == 'admin';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initTout();
  }

  @override
  void didUpdateWidget(ScanScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.actif != widget.actif) _synchroniserFlux();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _appAuPremierPlan = state == AppLifecycleState.resumed;
    _synchroniserFlux();
  }

  Future<void> _initTout() async {
    await _tfliteService.chargerModele();
    await _initCamera();
  }

  Future<void> _initCamera() async {
    if (kIsWeb) return setState(() => _isReady = true);

    try {
      if (_cameras.isEmpty) {
        _cameras = (widget.cameras != null && widget.cameras!.isNotEmpty)
            ? widget.cameras!
            : await availableCameras();
      }
      if (_cameras.isEmpty) {
        return setState(() => _error = "Aucune caméra détectée.");
      }

      if (_controller != null) {
        if (_controller!.value.isStreamingImages) {
          await _controller!.stopImageStream();
        }
        await _controller!.dispose();
      }

      _controller = CameraController(
        _cameras[_camIndex],
        ResolutionPreset.low,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.yuv420,
      );

      await _controller!.initialize();
      try {
        await _controller!.setFlashMode(FlashMode.off);
      } catch (_) {}

      if (mounted) {
        setState(() {
          _isReady = true;
          _error = null;
        });
        _synchroniserFlux();
      }
    } on CameraException catch (e) {
      if (mounted) setState(() => _error = "Erreur caméra : ${e.description}");
    }
  }

  void _demarrerFluxIA() {
    if (kIsWeb || !_tfliteService.isLoaded || _controller == null) return;
    if (_controller!.value.isStreamingImages) return;

    final cam = _cameras[_camIndex];
    final bool isFront = cam.lensDirection == CameraLensDirection.front;

    _controller!.startImageStream((CameraImage image) {
      if (_isDetecting || _isSaving || !mounted) return;
      _isDetecting = true;

      try {
        final sw = Stopwatch()..start();
        final resultats = _tfliteService.detecterSurFrame(
          image,
          sensorOrientation: cam.sensorOrientation,
          isFrontCamera: isFront,
          seuilConfiance: seuilConfiance,
        );
        sw.stop();

        final diag = ScannerQualiteService.analyser(
          cameraImage: image,
          detections: resultats,
          modeleDetectePersonne: _tfliteService.detecteClassePersonne,
        );

        if (mounted) {
          final double fps = sw.elapsedMilliseconds > 0
              ? (1000.0 / sw.elapsedMilliseconds).clamp(1.0, 60.0)
              : 30.0;
          setState(() {
            _detections = resultats;
            _decision = _stabilisateur.deciderStable(resultats, widget.equipementsRequis);
            _diagnostic = diag;
            _realFps = fps;
          });
        }
      } finally {
        _isDetecting = false;
      }
    });
  }

  bool get _doitAnalyser => widget.actif && _appAuPremierPlan;

  //le flux d'analyse ne tourne que si l'onglet Scan est visible et l'application au premier plan
  Future<void> _synchroniserFlux() async {
    final controller = _controller;
    if (kIsWeb || controller == null || !controller.value.isInitialized) return;

    if (_doitAnalyser) {
      _demarrerFluxIA();
      return;
    }
    if (!controller.value.isStreamingImages) return;

    try {
      await controller.stopImageStream();
    } catch (e) {
      debugPrint("Arrêt du flux caméra ignoré : $e");
    }
    if (!mounted) return;
    setState(_reinitialiserAnalyse);

    //l'état voulu a pu changer pendant l'arrêt (retour sur l'onglet, retour au premier plan)
    if (_doitAnalyser) _demarrerFluxIA();
  }

  //repart d'une analyse vierge (nouvelle personne, ou reprise après une pause)
  void _reinitialiserAnalyse() {
    _stabilisateur.reinitialiser();
    _detections = [];
    _decision = null;
    _diagnostic = const DiagnosticScan(erreur: TypeErreurScan.aucune);
  }

  //décision en cours ; avant la première image analysée, tout est considéré manquant
  ResultatDecision get _decisionCourante =>
      _decision ?? ResultatDecision(detectes: const {}, manquants: widget.equipementsRequis);

  //même règle pour l'affichage et pour l'enregistrement du passage
  EtatPortique get _etat => etatPortique(
        decision: _decision,
        imageExploitable: _diagnostic.estValide,
        equipementsRequis: widget.equipementsRequis,
      );

  String _libelleBouton(EtatPortique etat) {
    if (_isSaving) return 'Sauvegarde...';
    switch (etat) {
      case EtatPortique.accesAutorise:
        return 'Valider le passage';
      case EtatPortique.accesRefuse:
        return 'Vérifier l\'accès';
      case EtatPortique.controleImpossible:
        if (widget.equipementsRequis.isEmpty) return 'Aucun EPI obligatoire configuré';
        if (_tfliteService.isLoaded && _decision == null) return 'Analyse en cours...';
        return 'Contrôle impossible';
    }
  }

  //photo prise sans interrompre le flux d'analyse, pour rester au plus près des boîtes enregistrées
  Future<String?> _prendrePhoto() async {
    final controller = _controller;
    if (kIsWeb || controller == null || !controller.value.isInitialized) return null;

    try {
      final photo = await controller.takePicture().timeout(const Duration(milliseconds: 1000));
      return photo.path;
    } catch (e) {
      debugPrint("Caméra trop lente ou erreur ignorée : $e");
      return null;
    }
  }

  Future<void> _validerPassage() async {
    //l'état a pu changer entre l'affichage du bouton et l'appui
    if (_etat == EtatPortique.controleImpossible) return;

    //décision et boîtes figées à l'instant du clic, photo prise aussitôt après :
    //les trois décrivent la même scène.
    final decision = _decisionCourante;
    final detections = List<Detection>.from(_detections);
    setState(() => _isSaving = true);

    try {
      final photo = await _prendrePhoto();

      final cheminImage = await HistoriqueService.sauvegarderImageAvecBoites(
        rawImagePath: photo,
        detections: detections,
        idsRequis: widget.equipementsRequis.map((e) => e.id.toLowerCase()).toSet(),
      );

      await HistoriqueService.enregistrerPassage(
        decision,
        widget.equipementsRequis,
        1,
        seuilConfiance,
        _tfliteService.versionActive,
        cheminImage: cheminImage,
        utilisateurId: AuthService.utilisateurCourant?.id,
      );

      if (!mounted) return;
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => ResultatScanScreen(
            equipementsRequis: widget.equipementsRequis,
            decision: decision,
          ),
        ),
      );
      if (mounted) setState(_reinitialiserAnalyse);
    } catch (e) {
      debugPrint("Erreur de sauvegarde : $e");
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  void _switchCamera() {
    if (_cameras.length < 2) return;

    final currentDirection = _cameras[_camIndex].lensDirection;
    final targetDirection = currentDirection == CameraLensDirection.back
        ? CameraLensDirection.front
        : CameraLensDirection.back;

    final newIndex = _cameras.indexWhere((c) => c.lensDirection == targetDirection);

    setState(() {
      _isReady = false;
      _camIndex = newIndex != -1 ? newIndex : (_camIndex + 1) % _cameras.length;
    });

    _initCamera();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_controller != null && _controller!.value.isStreamingImages) {
      _controller!.stopImageStream();
    }
    _controller?.dispose();
    _tfliteService.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      return Scaffold(
        backgroundColor: Colors.black,
        body: Center(child: Text(_error!, style: const TextStyle(color: Colors.white))),
      );
    }
    if (!_isReady) {
      return const Scaffold(
        backgroundColor: Colors.black,
        body: Center(child: CircularProgressIndicator()),
      );
    }

    final resultat = _decisionCourante;
    final etat = _etat;
    final bool conforme = etat == EtatPortique.accesAutorise;
    bool isDetectedStable(Equipement eq) => resultat.detectes.containsKey(eq.id);

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (_controller?.value.isInitialized ?? false)
            CameraPreview(_controller!)
          else
            const ColoredBox(color: Colors.black),

          if (_detections.isNotEmpty)
            IgnorePointer(
              child: DetectionOverlay(
                detections: _detections,
                idsRequis: widget.equipementsRequis.map((e) => e.id.toLowerCase()).toSet(),
              ),
            ),

          Center(
            child: IgnorePointer(
              child: SizedBox(
                width: MediaQuery.of(context).size.width * 0.75,
                height: MediaQuery.of(context).size.height * 0.55,
                child: CustomPaint(
                  painter: ViseurPainter(conforme ? Colors.greenAccent : Colors.white38),
                ),
              ),
            ),
          ),

          Positioned(
            top: MediaQuery.of(context).padding.top + 10,
            left: 16,
            right: 16,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                BoutonRond(
                  icon: Icons.arrow_back,
                  onTap: () {
                    AuthService.utilisateurCourant = null;
                    Navigator.pushAndRemoveUntil(
                      context,
                      MaterialPageRoute(builder: (context) => const AccueilScreen()),
                      (Route<dynamic> route) => false,
                    );
                  },
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: Colors.black54,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: (_tfliteService.isLoaded ? Colors.greenAccent : Colors.orangeAccent)
                          .withValues(alpha: 0.7),
                    ),
                  ),
                  child: Text(
                    _tfliteService.isLoaded
                        ? '${_tfliteService.versionActive} • ${_realFps.toStringAsFixed(1)} FPS'
                        : 'MODE SECOURS (sans .tflite)',
                    style: TextStyle(
                      color: _tfliteService.isLoaded ? Colors.greenAccent : Colors.orangeAccent,
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                if (_estAdmin || _cameras.length > 1)
                  Row(
                    children: [
                      if (_estAdmin)
                        BoutonRond(
                          icon: Icons.history,
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(builder: (_) => const HistoryScreen()),
                          ),
                        ),
                      if (_cameras.length > 1) ...[
                        if (_estAdmin) const SizedBox(width: 8),
                        BoutonRond(icon: Icons.flip_camera_ios, onTap: _switchCamera),
                      ],
                    ],
                  )
                else
                  const SizedBox(width: 48),
              ],
            ),
          ),

          Positioned(
            top: MediaQuery.of(context).padding.top + 65,
            left: 16,
            right: 16,
            child: CarteStatutEpi(
              equipements: widget.equipementsRequis,
              isDetected: isDetectedStable,
              conforme: conforme,
            ),
          ),

          if (!_diagnostic.estValide && _tfliteService.isLoaded)
            Positioned(
              bottom: 92,
              left: 20,
              right: 20,
              child: BanniereErreurScan(diagnostic: _diagnostic),
            ),

          Positioned(
            bottom: 24,
            left: 20,
            right: 20,
            child: Column(
              children: [
                if (!_tfliteService.isLoaded) ...[
                  const Text(
                    'Modèle IA indisponible : aucun contrôle possible.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.orangeAccent,
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: conforme ? Colors.green : Colors.red[700],
                      disabledBackgroundColor: Colors.grey[800],
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    icon: _isSaving
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : Icon(conforme ? Icons.check : Icons.lock_outline, color: Colors.white),
                    label: Text(
                      _libelleBouton(etat),
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                    onPressed: (_isSaving ||
                            !_tfliteService.isLoaded ||
                            etat == EtatPortique.controleImpossible)
                        ? null
                        : _validerPassage,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
