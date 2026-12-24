import 'package:flutter/material.dart';
import '../modele/equipement.dart';
import '../service/auth_service.dart';
import '../service/equipement_custom_service.dart';
import '../service/modele_service.dart';
import 'scan/scanner.dart';
import 'admin/admin.dart';
import 'statistiques/statistiques.dart';
import 'historique/historique.dart';
import '../service/configuration_service.dart';

class NavigationScreen extends StatefulWidget {
  const NavigationScreen({super.key});

  @override
  State<NavigationScreen> createState() => _NavigationScreenState();
}

class _NavigationScreenState extends State<NavigationScreen> {
  int _currentIndex = 0;
  int _modeleReloadToken = 0;
  List<Equipement> _equipements = [];
  bool _isLoading = true;

  bool get _estAdmin => AuthService.utilisateurCourant?.role == 'admin';

  static const Map<String, (String, String)> _labelsMetadonnees = {
    'helmet': ('Casque de chantier', '🪖'),
    'vest': ('Gilet haute visibilité', '🦺'),
    'gloves': ('Gants de protection', '🧤'),
    'boots': ('Chaussures de sécurité', '🥾'),
    'goggles': ('Lunettes de protection', '🥽'),
    'ears': ('Protection auditive', '🎧'),
    'harness': ('Harnais de sécurité', '🧗'),
    'mask': ('Masque respiratoire', '😷'),
  };

  @override
  void initState() {
    super.initState();
    _chargerLabels();
  }

  Future<void> _chargerLabels() async {
    List<Equipement> liste = [];
    try {
      // Charge les labels depuis le modèle actif (importé ou assets/labels.txt)
      final List<String> lignes = await ModeleService.chargerLabelsActifs();

      liste = lignes.where((label) => label != 'person').map((label) {
        final meta = _labelsMetadonnees[label];
        return Equipement(
          id: label,
          nom: meta?.$1 ?? label,
          icon: meta?.$2 ?? '🛡️',
        );
      }).toList();
    } catch (e) {
      debugPrint("Erreur chargement labels : $e");
      liste = [
        Equipement(id: 'helmet', nom: 'Casque de chantier', icon: '🪖', isRequired: true),
        Equipement(id: 'vest', nom: 'Gilet haute visibilité', icon: '🦺', isRequired: true),
      ];
    }

    final persos = await EquipementCustomService.chargerEquipementsPersonnalises();
    for (final p in persos) {
      if (p.id == 'person') continue;
      if (!liste.any((e) => e.id == p.id)) {
        liste.add(p);
      }
    }

    Set<String> obligatoires;
    try {
      obligatoires = await ConfigurationService.chargerCodesObligatoires();
    } catch (e) {
      debugPrint('Erreur lecture EPI obligatoires : $e');
      obligatoires = ConfigurationService.obligatoiresParDefaut;
    }
    for (final e in liste) {
      e.isRequired = obligatoires.contains(e.id);
    }

    if (mounted) {
      setState(() {
        _equipements = liste;
        _isLoading = false;
      });
    }
  }

  /// Recharge les labels et force le ScanScreen à recharger le nouveau .tflite
  Future<void> _rechargerApresChangementModele() async {
    await _chargerLabels();
    if (mounted) {
      setState(() => _modeleReloadToken++);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Scaffold(
        backgroundColor: Colors.black,
        body: Center(child: CircularProgressIndicator(color: Colors.amber)),
      );
    }

    final equipementsRequis = _equipements.where((e) => e.isRequired && e.detectable).toList();

    // Un ouvrier n'a accès qu'à l'écran de Scan
    if (!_estAdmin) {
      return ScanScreen(
        key: ValueKey('scan_$_modeleReloadToken'),
        equipementsRequis: equipementsRequis,
      );
    }

    return Scaffold(
      body: IndexedStack(
        index: _currentIndex,
        children: [
          ScanScreen(
            key: ValueKey('scan_$_modeleReloadToken'),
            equipementsRequis: equipementsRequis,
            actif: _currentIndex == 0,
          ),
          AdminConfigScreen(
            equipements: _equipements,
            onChanged: (liste) {
            setState(() {});
            ConfigurationService.enregistrerObligatoires(liste).catchError(
              (e) => debugPrint('Erreur sauvegarde EPI obligatoires : $e'),
            );
            },
            onModeleChange: _rechargerApresChangementModele,
          ),
          StatistiquesScreen(key: ValueKey('stats_$_currentIndex')),
          const HistoryScreen(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _currentIndex,
        onDestinationSelected: (index) {
          setState(() => _currentIndex = index);
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.camera_alt_outlined),
            selectedIcon: Icon(Icons.camera_alt),
            label: 'Scan',
          ),
          NavigationDestination(
            icon: Icon(Icons.admin_panel_settings_outlined),
            selectedIcon: Icon(Icons.admin_panel_settings),
            label: 'Config',
          ),
          NavigationDestination(
            icon: Icon(Icons.insights_outlined),
            selectedIcon: Icon(Icons.insights),
            label: 'Stats',
          ),
          NavigationDestination(
            icon: Icon(Icons.history_outlined),
            selectedIcon: Icon(Icons.history),
            label: 'Historique',
          ),
        ],
      ),
    );
  }
}