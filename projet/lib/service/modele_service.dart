import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:tflite_flutter/tflite_flutter.dart';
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

  /// Vérifie qu'un modèle .tflite se charge correctement et que ses classes
  /// correspondent au fichier labels.txt. Lève une Exception explicite en cas d'erreur.
  static Future<void> _validerModele({
    required String tflitePath,
    required String labelsPath,
  }) async {
    final fichierTflite = File(tflitePath);
    final fichierLabels = File(labelsPath);

    if (!await fichierTflite.exists() || await fichierTflite.length() == 0) {
      throw Exception('Le fichier .tflite est introuvable ou vide.');
    }
    if (!await fichierLabels.exists()) {
      throw Exception('Le fichier labels.txt est introuvable.');
    }

    final contenuLabels = await fichierLabels.readAsString();
    final labels = contenuLabels
        .split('\n')
        .map((l) => l.trim().toLowerCase())
        .where((l) => l.isNotEmpty)
        .toList();

    if (labels.isEmpty) {
      throw Exception('Le fichier labels.txt est vide.');
    }

    Interpreter? testInterpreter;
    try {
      testInterpreter = Interpreter.fromFile(fichierTflite);
      final outShape = testInterpreter.getOutputTensor(0).shape;

      if (outShape.length == 3) {
        final int nbCanaux = outShape[1] < outShape[2] ? outShape[1] : outShape[2];
        final int nbClassesModele = nbCanaux - 4;
        if (nbClassesModele != labels.length) {
          throw Exception(
            'Incohérence de classes : le modèle attend $nbClassesModele classe(s), '
            'mais labels.txt en contient ${labels.length}.',
          );
        }
      }
    } catch (e) {
      if (e is Exception && e.toString().contains('Incohérence de classes')) {
        rethrow;
      }
      throw Exception('Modèle TFLite invalide ou incompatible : $e');
    } finally {
      testInterpreter?.close();
    }
  }

  /// Valide le .tflite + labels.txt, copie dans le stockage interne, met à jour la BDD et active le modèle
  static Future<ModeleIA> installerNouveauModele({
    required String version,
    required String sourceTflitePath,
    required String sourceLabelsPath,
  }) async {
    // 1. Valider avant de copier ou d'enregistrer en BDD
    await _validerModele(
      tflitePath: sourceTflitePath,
      labelsPath: sourceLabelsPath,
    );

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

    // 2. Désactive les anciens modèles puis insère et active le nouveau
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

  /// Active un modèle existant par son id (après validation), ou repasse sur les assets si id == null
  static Future<void> activerModele(int? idModele) async {
    if (kIsWeb) return;
    final db = await BaseDonnees.instance;

    if (idModele != null) {
      final rows = await db.query(
        'modele',
        where: 'id = ?',
        whereArgs: [idModele],
        limit: 1,
      );
      if (rows.isEmpty) {
        throw Exception('Modèle introuvable en base de données.');
      }
      final cible = ModeleIA.fromMap(rows.first);
      await _validerModele(
        tflitePath: cible.fichierTflite,
        labelsPath: cible.fichierLabels,
      );

      await db.update('modele', {'actif': 0});
      await db.update(
        'modele',
        {'actif': 1},
        where: 'id = ?',
        whereArgs: [idModele],
      );
      await _synchroniserEquipementsDetectables(cible.fichierLabels);
    } else {
      await db.update('modele', {'actif': 0});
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
