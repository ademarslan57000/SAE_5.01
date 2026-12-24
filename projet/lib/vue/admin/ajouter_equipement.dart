import 'dart:io';
import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import '../../modele/equipement.dart';
import '../../service/equipement_custom_service.dart';
import '../../service/auth_service.dart';

class AjouterEquipementScreen extends StatefulWidget {
  final Equipement? equipementInitial;

  const AjouterEquipementScreen({super.key, this.equipementInitial});

  @override
  State<AjouterEquipementScreen> createState() => _AjouterEquipementScreenState();
}

class _AjouterEquipementScreenState extends State<AjouterEquipementScreen> {
  // 0 = Configuration, 1 = Capture guidée (20 photos), 2 = Récapitulatif & Export
  int _etape = 0;

  // Pré-rempli avec l'équipement de démo : le masque
  final _formKey = GlobalKey<FormState>();
  final TextEditingController _nomController = TextEditingController(text: 'Masque respiratoire');
  String _iconeChoisie = '😷';
  Equipement? _equipementCree;

  static const List<String> _iconesDisponibles = [
    '😷', '🧗', '🥽', '🎧', '🧤', '🥾', '🦺', '🪖', '🛡️', '🔦',
  ];

  // Consignes issues de dataset/personnalisation/PROTOCOLE_COLLECTE.md (section 7)
  List<String> _consignes = [];

  // 20 emplacements fixes (index 0 -> mask_photo_01.jpg ... index 19 -> mask_photo_20.jpg)
  final List<String?> _photosSlots =
      List<String?>.filled(EquipementCustomService.objectifPhotos, null);

  CameraController? _cameraController;
  bool _cameraPrete = false;
  bool _captureEnCours = false;
  bool _exportEnCours = false;
  bool _exportTermine = false;

  int get _nombrePhotosCapturees => _photosSlots.where((e) => e != null).length;

  int get _prochainSlotIndex {
    final idx = _photosSlots.indexWhere((e) => e == null);
    return idx == -1 ? EquipementCustomService.objectifPhotos - 1 : idx;
  }

  @override
  void initState() {
    super.initState();
    if (widget.equipementInitial != null) {
      _equipementCree = widget.equipementInitial;
      _nomController.text = widget.equipementInitial!.nom;
      _iconeChoisie = widget.equipementInitial!.icon;
      _reprendreCaptureExistante();
    }
  }

  Future<void> _reprendreCaptureExistante() async {
    final consignesChargees = await EquipementCustomService.chargerConsignesProtocole(
      nomEquipement: _equipementCree!.nom,
    );
    final photos = await EquipementCustomService.chargerPhotosExistantes(_equipementCree!);
    if (!mounted) return;
    setState(() {
      _photosSlots.setAll(0, photos);
      _consignes = consignesChargees;
      _etape = _nombrePhotosCapturees >= EquipementCustomService.objectifPhotos ? 2 : 1;
    });
    if (_etape == 1) {
      await _initialiserCamera();
    }
  }

  Future<void> _validerFormulaireEtDemarrerCapture() async {
    if (!_formKey.currentState!.validate()) return;

    final Equipement eq;
    try {
      eq = await EquipementCustomService.creerEquipementPersonnalise(
        nom: _nomController.text,
        icone: _iconeChoisie,
      );
    } on EquipementExistantException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message), backgroundColor: Colors.red),
      );
      return;
    }

    final consignesChargees = await EquipementCustomService.chargerConsignesProtocole(
      nomEquipement: _nomController.text,
    );

    setState(() {
      _equipementCree = eq;
      _consignes = consignesChargees;
      _etape = 1;
    });

    await _initialiserCamera();
  }

  Future<void> _initialiserCamera() async {
    if (kIsWeb) {
      setState(() => _cameraPrete = true);
      return;
    }

    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) {
        setState(() => _cameraPrete = true);
        return;
      }
      final backCam = cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.back,
        orElse: () => cameras.first,
      );
      _cameraController = CameraController(
        backCam,
        ResolutionPreset.medium,
        enableAudio: false,
      );
      await _cameraController!.initialize();
      if (mounted) {
        setState(() => _cameraPrete = true);
      }
    } catch (e) {
      debugPrint('Caméra indisponible pour capture guidée : $e');
      if (mounted) setState(() => _cameraPrete = true);
    }
  }

  Future<void> _prendreUnePhoto() async {
    if (_captureEnCours || _equipementCree == null) return;
    if (_nombrePhotosCapturees >= EquipementCustomService.objectifPhotos) return;

    final int slotIndex = _prochainSlotIndex;
    final int numeroPhoto = slotIndex + 1;

    setState(() => _captureEnCours = true);
    try {
      String? tempPath;
      if (!kIsWeb && _cameraController != null && _cameraController!.value.isInitialized) {
        final xfile = await _cameraController!.takePicture();
        tempPath = xfile.path;
      }

      final savedPath = await EquipementCustomService.enregistrerPhotoCapture(
        equipement: _equipementCree!,
        sourceTempPath: tempPath,
        numeroPhoto: numeroPhoto,
      );

      if (mounted) {
        setState(() {
          _photosSlots[slotIndex] = savedPath;
          if (_nombrePhotosCapturees >= EquipementCustomService.objectifPhotos) {
            _etape = 2;
          }
        });
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Erreur lors de la capture : $e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _captureEnCours = false);
    }
  }

  Future<void> _supprimerPhotoSlot(int slotIndex) async {
    final chemin = _photosSlots[slotIndex];
    if (chemin == null) return;

    await EquipementCustomService.supprimerPhotoCapture(chemin);
    if (mounted) {
      setState(() {
        _photosSlots[slotIndex] = null;
        if (_etape == 2) {
          _etape = 1;
        }
      });
    }
  }

  Future<void> _exporterDataset() async {
    if (_equipementCree == null || _exportEnCours) return;
    setState(() => _exportEnCours = true);

    try {
      final zipPath = await EquipementCustomService.exporterDatasetZip(
        equipement: _equipementCree!,
        cheminsPhotos: _photosSlots,
        consignes: _consignes,
      );

      if (mounted) {
        setState(() => _exportTermine = true);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Archive exportée : ${p.basename(zipPath)}'),
            backgroundColor: Colors.green,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Erreur export ZIP : $e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _exportEnCours = false);
    }
  }

  Future<bool> _confirmerSortie() async {
    if (_etape != 1 || _nombrePhotosCapturees == 0) return true;
    final res = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Quitter la capture guidée ?'),
        content: Text(
          'Vous avez capturé $_nombrePhotosCapturees/${EquipementCustomService.objectifPhotos} photo(s). '
          'Voulez-vous vraiment quitter cet écran ?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Continuer'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            child: const Text('Quitter'),
          ),
        ],
      ),
    );
    return res ?? false;
  }

  @override
  void dispose() {
    _nomController.dispose();
    _cameraController?.dispose();
    super.dispose();
  }

  // --- ÉTAPE 0 : CONFIGURATION ---
  Widget _buildEtapeFormulaire() {
    final previewCode = EquipementCustomService.genererCodeClasse(_nomController.text);

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: const [
                    Icon(Icons.add_a_photo, color: Colors.amber, size: 28),
                    SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Équipement de démonstration pré-configuré (Masque). Lancez la capture guidée des 20 photos du protocole.',
                        style: TextStyle(fontSize: 13),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 20),
            TextFormField(
              controller: _nomController,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: 'Nom de l\'équipement',
                prefixIcon: const Icon(Icons.label_outline),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              ),
              validator: (val) =>
                  (val == null || val.trim().length < 2) ? 'Entrez un nom valide' : null,
            ),
            const SizedBox(height: 10),
            Text(
              'Fichiers générés : ${previewCode}_photo_01.jpg → ${previewCode}_photo_20.jpg',
              style: TextStyle(color: Colors.amber[200], fontSize: 12),
            ),
            const SizedBox(height: 24),
            const Text('Icône associée :', style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 10),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: _iconesDisponibles.map((ico) {
                final selected = ico == _iconeChoisie;
                return InkWell(
                  onTap: () => setState(() => _iconeChoisie = ico),
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    width: 52,
                    height: 52,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: selected ? Colors.amber.withValues(alpha: 0.25) : Colors.white10,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: selected ? Colors.amber : Colors.white24,
                        width: selected ? 2 : 1,
                      ),
                    ),
                    child: Text(ico, style: const TextStyle(fontSize: 26)),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 32),
            SizedBox(
              height: 52,
              child: ElevatedButton.icon(
                onPressed: _validerFormulaireEtDemarrerCapture,
                icon: const Icon(Icons.camera_alt),
                label: const Text(
                  'Démarrer la capture (20 photos)',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.amber,
                  foregroundColor: Colors.black,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // --- ÉTAPE 1 : CAPTURE GUIDÉE UNE PAR UNE ---
  Widget _buildEtapeCapture() {
    final int count = _nombrePhotosCapturees;
    const int total = EquipementCustomService.objectifPhotos;
    final int slotActuel = _prochainSlotIndex;
    final String numStr = (slotActuel + 1).toString().padLeft(2, '0');
    final String nomFichierProchain = '${_equipementCree!.id}_photo_$numStr.jpg';
    final String consigneActuelle =
        slotActuel < _consignes.length ? _consignes[slotActuel] : 'Photo ${slotActuel + 1}/$total';

    final List<int> slotsRemplis = [];
    for (int i = 0; i < total; i++) {
      if (_photosSlots[i] != null) slotsRemplis.add(i);
    }

    return Column(
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          color: Colors.black87,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    '${_equipementCree!.icon} ${_equipementCree!.nom}',
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.amber.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.amber),
                    ),
                    child: Text(
                      '$count / $total',
                      style: const TextStyle(color: Colors.amber, fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: count / total,
                  minHeight: 8,
                  backgroundColor: Colors.white12,
                  color: Colors.amber,
                ),
              ),
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.amber.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.amber.withValues(alpha: 0.6)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      consigneActuelle,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Fichier : $nomFichierProchain',
                      style: TextStyle(color: Colors.amber[200], fontSize: 11),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),

        Expanded(
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (_cameraPrete && (_cameraController?.value.isInitialized ?? false))
                CameraPreview(_cameraController!)
              else
                Container(
                  color: Colors.black,
                  alignment: Alignment.center,
                  child: const Text(
                    'Aperçu caméra prêt\n(Appuyez sur le déclencheur)',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white54),
                  ),
                ),
              Center(
                child: Container(
                  width: 240,
                  height: 240,
                  decoration: BoxDecoration(
                    border: Border.all(color: Colors.amber.withValues(alpha: 0.7), width: 2),
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
              ),
            ],
          ),
        ),

        Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 18),
          color: Colors.black,
          child: Column(
            children: [
              if (slotsRemplis.isNotEmpty)
                SizedBox(
                  height: 66,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: slotsRemplis.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (context, idx) {
                      final slot = slotsRemplis[idx];
                      final path = _photosSlots[slot]!;
                      return Stack(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: Image.file(
                              File(path),
                              width: 58,
                              height: 58,
                              fit: BoxFit.cover,
                            ),
                          ),
                          Positioned(
                            bottom: 2,
                            left: 2,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                              decoration: BoxDecoration(
                                color: Colors.black87,
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                '#${(slot + 1).toString().padLeft(2, '0')}',
                                style: const TextStyle(color: Colors.amber, fontSize: 10),
                              ),
                            ),
                          ),
                          Positioned(
                            top: 0,
                            right: 0,
                            child: GestureDetector(
                              onTap: () => _supprimerPhotoSlot(slot),
                              child: Container(
                                decoration: const BoxDecoration(
                                  color: Colors.red,
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(Icons.close, size: 16, color: Colors.white),
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                height: 54,
                child: ElevatedButton.icon(
                  onPressed: _captureEnCours ? null : _prendreUnePhoto,
                  icon: _captureEnCours
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black),
                        )
                      : const Icon(Icons.camera, size: 26),
                  label: Text(
                    _captureEnCours
                        ? 'Enregistrement...'
                        : 'Capturer Photo ${slotActuel + 1}/$total',
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.amber,
                    foregroundColor: Colors.black,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // --- ÉTAPE 2 : RÉCAPITULATIF & EXPORT ZIP ---
  Widget _buildEtapeExport() {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Card(
            color: Colors.green.withValues(alpha: 0.15),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  const Icon(Icons.check_circle, color: Colors.greenAccent, size: 30),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      '$_nombrePhotosCapturees/20 photos enregistrées (${_equipementCree!.id}_photo_01.jpg à _20.jpg).',
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: GridView.builder(
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 4,
                crossAxisSpacing: 8,
                mainAxisSpacing: 8,
              ),
              itemCount: EquipementCustomService.objectifPhotos,
              itemBuilder: (context, index) {
                final path = _photosSlots[index];
                final numStr = (index + 1).toString().padLeft(2, '0');
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: path != null
                          ? Image.file(File(path), fit: BoxFit.cover)
                          : Container(color: Colors.white10),
                    ),
                    Positioned(
                      bottom: 4,
                      left: 4,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                        decoration: BoxDecoration(
                          color: Colors.black87,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          '#$numStr',
                          style: const TextStyle(fontSize: 10, color: Colors.amber),
                        ),
                      ),
                    ),
                    if (path != null)
                      Positioned(
                        top: 2,
                        right: 2,
                        child: GestureDetector(
                          onTap: () => _supprimerPhotoSlot(index),
                          child: Container(
                            decoration: const BoxDecoration(color: Colors.red, shape: BoxShape.circle),
                            child: const Icon(Icons.close, size: 15, color: Colors.white),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 52,
            child: ElevatedButton.icon(
              onPressed: _exportEnCours ? null : _exporterDataset,
              icon: _exportEnCours
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : const Icon(Icons.archive),
              label: Text(
                _exportEnCours
                    ? 'Création de l\'archive ZIP...'
                    : (_exportTermine ? 'Ré-exporter le dataset (.zip)' : 'Exporter le dataset (.zip)'),
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.blueAccent,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 48,
            child: OutlinedButton.icon(
              onPressed: () => Navigator.pop(context, _equipementCree),
              icon: const Icon(Icons.done),
              label: const Text('Terminer et ajouter à la liste'),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (AuthService.utilisateurCourant?.role != 'admin') {
      return Scaffold(
        appBar: AppBar(title: const Text('Accès refusé')),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'Seul un administrateur peut ajouter un équipement.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 16, color: Colors.redAccent),
            ),
          ),
        ),
      );
    }

    return PopScope(
      canPop: _etape != 1 || _nombrePhotosCapturees == 0,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        final quitter = await _confirmerSortie();
        if (quitter && context.mounted) {
          Navigator.pop(context, _equipementCree);
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Ajouter un équipement'),
        ),
        body: _etape == 0
            ? _buildEtapeFormulaire()
            : (_etape == 1 ? _buildEtapeCapture() : _buildEtapeExport()),
      ),
    );
  }
}
