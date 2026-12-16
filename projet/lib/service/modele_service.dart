import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import '../modele/modele_ia.dart';
import 'base_donnees.dart';

class ModeleService {
  /// Retourne le modèle importé actuellement actif (ou null si on utilise le modèle intégré aux assets)
  static Future<ModeleIA?> getModeleActif() async {
    if (kIsWeb) return null;
    try {
      final db = await BaseDonnees.instance;
      final rows = await db.query(
        'modele',
        where: 'actif = 1',
        orderBy: 'id DESC',
        limit: 1,
      );
      if (rows.isEmpty) return null;

      final modele = ModeleIA.fromMap(rows.first);
      final tfliteExiste = File(modele.fichierTflite).existsSync();
      final labelsExiste = File(modele.fichierLabels).existsSync();
      return (tfliteExiste && labelsExiste) ? modele : null;
    } catch (e) {
      debugPrint('Erreur lecture modèle actif : $e');
      return null;
    }
  }

  /// Liste tous les modèles installés en base SQLite
  static Future<List<ModeleIA>> listerModeles() async {
    if (kIsWeb) return [];
    final db = await BaseDonnees.instance;
    final rows = await db.query('modele', orderBy: 'id DESC');
    return rows.map((r) => ModeleIA.fromMap(r)).toList();
  }

  /// Charge les labels du modèle actif (fichier importé ou assets/labels.txt par défaut)
  static Future<List<String>> chargerLabelsActifs() async {
    final actif = await getModeleActif();
    String contenu;
    if (actif != null) {
      contenu = await File(actif.fichierLabels).readAsString();
    } else {
      contenu = await rootBundle.loadString('assets/labels.txt');
    }
    return contenu
        .split('\n')
        .map((l) => l.trim().toLowerCase())
        .where((l) => l.isNotEmpty)
        .toList();
  }

  /// Copie le .tflite + labels.txt dans le stockage interne, met à jour la BDD et active le modèle
  static Future<ModeleIA> installerNouveauModele({
    required String version,
    required String sourceTflitePath,
    required String sourceLabelsPath,
  }) async {
    final appDir = await getApplicationDocumentsDirectory();
    final versionClean = version.trim().replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    final dossier = Directory(
      p.join(appDir.path, 'modeles', '${DateTime.now().millisecondsSinceEpoch}_$versionClean'),
    );
    await dossier.create(recursive: true);

    final destTflite = p.join(dossier.path, 'model.tflite');
    final destLabels = p.join(dossier.path, 'labels.txt');

    await File(sourceTflitePath).copy(destTflite);
    await File(sourceLabelsPath).copy(destLabels);

    final db = await BaseDonnees.instance;

    // Désactive les anciens modèles puis insère et active le nouveau
    await db.update('modele', {'actif': 0});
    final dateIso = DateTime.now().toIso8601String();
    final id = await db.insert('modele', {
      'version': version.trim(),
      'fichier_tflite': destTflite,
      'fichier_labels': destLabels,
      'date_installation': dateIso,
      'actif': 1,
    });

    await _synchroniserEquipementsDetectables(destLabels);

    return ModeleIA(
      id: id,
      version: version.trim(),
      fichierTflite: destTflite,
      fichierLabels: destLabels,
      dateInstallation: dateIso,
      actif: true,
    );
  }

  /// Active un modèle existant par son id, ou repasse sur le modèle intégré aux assets si id == null
  static Future<void> activerModele(int? idModele) async {
    if (kIsWeb) return;
    final db = await BaseDonnees.instance;
    await db.update('modele', {'actif': 0});

    if (idModele != null) {
      await db.update(
        'modele',
        {'actif': 1},
        where: 'id = ?',
        whereArgs: [idModele],
      );
      final actif = await getModeleActif();
      if (actif != null) {
        await _synchroniserEquipementsDetectables(actif.fichierLabels);
      }
    }
  }

  /// Supprime un modèle importé du disque et de SQLite
  static Future<void> supprimerModele(ModeleIA modele) async {
    if (kIsWeb) return;
    final db = await BaseDonnees.instance;
    await db.delete('modele', where: 'id = ?', whereArgs: [modele.id]);
    try {
      final parentDir = File(modele.fichierTflite).parent;
      if (await parentDir.exists()) {
        await parentDir.delete(recursive: true);
      }
    } catch (_) {}
  }

  /// Passe detectable = 1 sur les équipements reconnus par le nouveau labels.txt
  static Future<void> _synchroniserEquipementsDetectables(String labelsPath) async {
    final contenu = await File(labelsPath).readAsString();
    final classes = contenu
        .split('\n')
        .map((l) => l.trim().toLowerCase())
        .where((l) => l.isNotEmpty && l != 'person')
        .toList();

    final db = await BaseDonnees.instance;
    for (final code in classes) {
      final existing = await db.query(
        'equipement',
        where: 'code_classe = ?',
        whereArgs: [code],
      );
      if (existing.isNotEmpty) {
        await db.update(
          'equipement',
          {'detectable': 1},
          where: 'code_classe = ?',
          whereArgs: [code],
        );
      } else {
        await db.insert('equipement', {
          'code_classe': code,
          'nom_affiche': code,
          'icone': '🛡️',
          'personnalise': 1,
          'detectable': 1,
        });
      }
    }
  }
}