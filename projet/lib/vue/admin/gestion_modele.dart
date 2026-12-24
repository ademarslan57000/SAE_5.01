import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import '../../modele/modele_ia.dart';
import '../../service/auth_service.dart';
import '../../service/modele_service.dart';

class GestionModeleScreen extends StatefulWidget {
  const GestionModeleScreen({super.key});

  @override
  State<GestionModeleScreen> createState() => _GestionModeleScreenState();
}

class _GestionModeleScreenState extends State<GestionModeleScreen> {
  final TextEditingController _versionController = TextEditingController(text: 'v3-masque');
  String? _tflitePath;
  String? _labelsPath;

  List<ModeleIA> _modeles = [];
  ModeleIA? _modeleActif;
  List<String> _labelsActifs = [];
  bool _chargement = true;
  bool _installationEnCours = false;
  bool _aModifie = false;

  @override
  void initState() {
    super.initState();
    _chargerDonnees();
  }

  Future<void> _chargerDonnees() async {
    setState(() => _chargement = true);
    final liste = await ModeleService.listerModeles();
    final actif = await ModeleService.getModeleActif();
    final labels = await ModeleService.chargerLabelsActifs();
    if (mounted) {
      setState(() {
        _modeles = liste;
        _modeleActif = actif;
        _labelsActifs = labels;
        _chargement = false;
      });
    }
  }

  Future<void> _choisirTflite() async {
    final files = await FilePicker.pickFiles();
    if (files.isEmpty || files.first.path == null) return;

    final path = files.first.path!;
    if (!path.toLowerCase().endsWith('.tflite')) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Veuillez sélectionner un fichier avec l\'extension .tflite'),
            backgroundColor: Colors.red,
          ),
        );
      }
      return;
    }
    setState(() => _tflitePath = path);
  }

  Future<void> _choisirLabels() async {
    final files = await FilePicker.pickFiles();
    if (files.isEmpty || files.first.path == null) return;

    final path = files.first.path!;
    if (!path.toLowerCase().endsWith('.txt')) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Veuillez sélectionner un fichier texte labels.txt'),
            backgroundColor: Colors.red,
          ),
        );
      }
      return;
    }
    setState(() => _labelsPath = path);
  }

  Future<void> _installerModele() async {
    if (_versionController.text.trim().isEmpty || _tflitePath == null || _labelsPath == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Renseignez une version et sélectionnez les fichiers .tflite et labels.txt.'),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    setState(() => _installationEnCours = true);
    try {
      await ModeleService.installerNouveauModele(
        version: _versionController.text,
        sourceTflitePath: _tflitePath!,
        sourceLabelsPath: _labelsPath!,
      );
      _aModifie = true;
      setState(() {
        _tflitePath = null;
        _labelsPath = null;
      });
      await _chargerDonnees();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Nouveau modèle installé et activé sur le scanner.'),
            backgroundColor: Colors.green,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Erreur installation : $e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _installationEnCours = false);
    }
  }

  Future<void> _basculerModele(int? id) async {
    await ModeleService.activerModele(id);
    _aModifie = true;
    await _chargerDonnees();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(id == null ? 'Modèle intégré (v2) réactivé.' : 'Modèle activé.'),
          backgroundColor: Colors.green,
        ),
      );
    }
  }

  @override
  void dispose() {
    _versionController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (AuthService.utilisateurCourant?.role != 'admin') {
      return Scaffold(
        appBar: AppBar(title: const Text('Accès refusé')),
        body: const Center(child: Text('Réservé aux administrateurs.')),
      );
    }

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.pop(context, _aModifie);
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Modèle IA embarqué'),
          leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            onPressed: () => Navigator.pop(context, _aModifie),
          ),
        ),
        body: _chargement
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  // Carte du modèle actif
                  Card(
                    color: Colors.green.withValues(alpha: 0.14),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.memory, color: Colors.greenAccent),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  _modeleActif != null
                                      ? 'Modèle actif : ${_modeleActif!.version} (importé)'
                                      : 'Modèle actif : v2 intégré (assets)',
                                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Classes reconnues (${_labelsActifs.length}) : ${_labelsActifs.join(', ')}',
                            style: const TextStyle(fontSize: 12, color: Colors.white70),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),

                  // Formulaire d'import
                  const Text(
                    'Importer un modèle réentraîné',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 10),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          TextField(
                            controller: _versionController,
                            decoration: InputDecoration(
                              labelText: 'Nom / version du modèle',
                              hintText: 'Ex: v3-masque',
                              prefixIcon: const Icon(Icons.tag),
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                            ),
                          ),
                          const SizedBox(height: 12),
                          OutlinedButton.icon(
                            onPressed: _choisirTflite,
                            icon: const Icon(Icons.upload_file),
                            label: Text(
                              _tflitePath == null
                                  ? 'Choisir le fichier .tflite'
                                  : 'Modèle : ${p.basename(_tflitePath!)}',
                            ),
                          ),
                          const SizedBox(height: 8),
                          OutlinedButton.icon(
                            onPressed: _choisirLabels,
                            icon: const Icon(Icons.list_alt),
                            label: Text(
                              _labelsPath == null
                                  ? 'Choisir le fichier labels.txt'
                                  : 'Labels : ${p.basename(_labelsPath!)}',
                            ),
                          ),
                          const SizedBox(height: 14),
                          SizedBox(
                            height: 48,
                            child: ElevatedButton.icon(
                              onPressed: _installationEnCours ? null : _installerModele,
                              icon: _installationEnCours
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(strokeWidth: 2),
                                    )
                                  : const Icon(Icons.system_update_alt),
                              label: Text(
                                _installationEnCours
                                    ? 'Installation...'
                                    : 'Installer et activer le modèle',
                                style: const TextStyle(fontWeight: FontWeight.bold),
                              ),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.amber,
                                foregroundColor: Colors.black,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),

                  // Liste des versions disponibles
                  const Text(
                    'Versions disponibles',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  Card(
                    child: ListTile(
                      leading: Icon(
                        _modeleActif == null ? Icons.check_circle : Icons.radio_button_unchecked,
                        color: _modeleActif == null ? Colors.greenAccent : Colors.grey,
                      ),
                      title: const Text('Modèle intégré par défaut (v2-assets)'),
                      subtitle: const Text('Embarqué dans l\'APK'),
                      onTap: _modeleActif == null ? null : () => _basculerModele(null),
                    ),
                  ),
                  ..._modeles.map((m) {
                    return Card(
                      child: ListTile(
                        leading: Icon(
                          m.actif ? Icons.check_circle : Icons.radio_button_unchecked,
                          color: m.actif ? Colors.greenAccent : Colors.grey,
                        ),
                        title: Text(m.version, style: const TextStyle(fontWeight: FontWeight.w600)),
                        subtitle: Text('Installé le ${m.dateInstallation.split('T').first}'),
                        trailing: m.actif
                            ? const Chip(label: Text('Actif', style: TextStyle(fontSize: 11)))
                            : IconButton(
                                icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
                                  onPressed: () async {
                                  final confirme = await showDialog<bool>(
                                    context: context,
                                    builder: (ctx) => AlertDialog(
                                      title: const Text('Supprimer ce modèle ?'),
                                      content: Text(
                                        'Le modèle « ${m.version} » et ses fichiers seront supprimés définitivement.',
                                      ),
                                      actions: [
                                        TextButton(
                                          onPressed: () => Navigator.pop(ctx, false),
                                          child: const Text('Annuler'),
                                        ),
                                        ElevatedButton(
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor: Colors.red,
                                            foregroundColor: Colors.white,
                                          ),
                                          onPressed: () => Navigator.pop(ctx, true),
                                          child: const Text('Supprimer le modèle'),
                                        ),
                                      ],
                                    ),
                                  );
                                  if (confirme == true) {
                                    await ModeleService.supprimerModele(m);
                                    await _chargerDonnees();
                                  }
                                },
                              ),
                        onTap: m.actif ? null : () => _basculerModele(m.id),
                      ),
                    );
                  }),
                ],
              ),
      ),
    );
  }
}