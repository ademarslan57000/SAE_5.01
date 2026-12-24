import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../modele/equipement.dart';
import 'base_donnees.dart';

class EquipementExistantException implements Exception {
  final String message;
  const EquipementExistantException(this.message);

  @override
  String toString() => message;
}

class EquipementCustomService {
  static const int objectifPhotos = 20;
  static const String cheminProtocoleAsset = 'assets/PROTOCOLE_COLLECTE.md';

  static const List<String> _consignesSecours = [
    'Photo 1/20 : de face, à 2 m, masque porté',
    'Photo 2/20 : de face, à 1 m, masque porté',
    'Photo 3/20 : de face, à 3 m, masque porté',
    'Photo 4/20 : de face, éclairage fort, masque porté',
    'Photo 5/20 : profil gauche 45°, à 2 m, masque porté',
    'Photo 6/20 : profil droit 45°, à 2 m, masque porté',
    'Photo 7/20 : profil gauche 90°, à 2 m, masque porté',
    'Photo 8/20 : profil droit 90°, à 2 m, masque porté',
    'Photo 9/20 : légère contre-plongée, à 2 m, masque porté',
    'Photo 10/20 : légère plongée, à 2 m, masque porté',
    'Photo 11/20 : de face avec casque de chantier, à 2 m, masque porté',
    'Photo 12/20 : profil 45° avec casque et gilet, à 2 m, masque porté',
    'Photo 13/20 : de face en mouvement léger, à 2 m, masque porté',
    'Photo 14/20 : arrière-plan encombré (chantier), à 2 m, masque porté',
    'Photo 15/20 : lumière faible / contre-jour, à 2 m, masque porté',
    'Photo 16/20 : masque tenu seul de face, à 1 m',
    'Photo 17/20 : masque tenu seul de trois-quarts, à 1 m',
    'Photo 18/20 : masque posé sur une surface neutre, vue de dessus',
    'Photo 19/20 : de face, opérateur différent ou posture différente, à 2 m, masque porté',
    'Photo 20/20 : de face au niveau du portique, à 2 m, masque porté',
  ];

  /// Normalise le nom en code_classe compatible avec labels.txt (ex: "Masque respiratoire" -> "mask")
  static String genererCodeClasse(String nom) {
    const accents = 'àáâãäåçèéêëìíîïñòóôõöùúûüýÿ';
    const sansAccents = 'aaaaaaceeeeiiiinooooouuuuyy';
    String s = nom.trim().toLowerCase();
    for (int i = 0; i < accents.length; i++) {
      s = s.replaceAll(accents[i], sansAccents[i]);
    }
    if (s.startsWith('masque')) return 'mask';
    if (s.startsWith('harnais')) return 'harness';

    s = s.replaceAll(RegExp(r'[^a-z0-9]+'), '_');
    s = s.replaceAll(RegExp(r'^_+|_+$'), '');
    return s.isEmpty ? 'epi_perso' : s;
  }

  /// Charge les 20 consignes de la section 7 de assets/PROTOCOLE_COLLECTE.md
  static Future<List<String>> chargerConsignesProtocole({
    String nomEquipement = 'masque',
  }) async {
    List<String> consignes = [];

    try {
      final contenu = await rootBundle.loadString(cheminProtocoleAsset);
      final lignes = contenu.split('\n');

      bool dansSection7 = false;
      final regexDebutSection7 = RegExp(r'^#{1,4}\s*7[\.\s\-\)]');
      final regexSectionSuivante = RegExp(r'^#{1,4}\s*8[\.\s\-\)]');
      final regexPhoto = RegExp(r'Photo\s*(\d{1,2})\s*/\s*20\s*:?\s*(.+)', caseSensitive: false);

      for (final ligneBrute in lignes) {
        final ligne = ligneBrute.trim();

        if (regexDebutSection7.hasMatch(ligne)) {
          dansSection7 = true;
          continue;
        }
        if (dansSection7 && regexSectionSuivante.hasMatch(ligne)) {
          break;
        }

        if (dansSection7) {
          final propre = ligne
              .replaceAll('**', '')
              .replaceFirst(RegExp(r'^[-*•]\s*'), '')
              .replaceFirst(RegExp(r'^\d+[\.\)]\s*'), '')
              .trim();

          final match = regexPhoto.firstMatch(propre);
          if (match != null) {
            final numPhoto = match.group(1)!;
            final detail = match.group(2)!.trim();
            consignes.add('Photo $numPhoto/20 : $detail');
          }
        }
      }
    } catch (e) {
      debugPrint('Lecture $cheminProtocoleAsset impossible (utilisation du protocole intégré) : $e');
    }

    if (consignes.length < objectifPhotos) {
      consignes = List<String>.from(_consignesSecours);
    } else if (consignes.length > objectifPhotos) {
      consignes = consignes.sublist(0, objectifPhotos);
    }

    final nomClean = nomEquipement.trim().toLowerCase();
    if (nomClean.isNotEmpty && !nomClean.startsWith('masque')) {
      consignes = consignes
          .map((c) => c.replaceAll(RegExp(r'\bmasque\b', caseSensitive: false), nomEquipement.trim()))
          .toList();
    }

    return consignes;
  }

  /// Insère ou met à jour l'équipement personnalisé dans SQLite
  static Future<Equipement> creerEquipementPersonnalise({
    required String nom,
    required String icone,
  }) async {
    final db = await BaseDonnees.instance;
    final String codeClasse = genererCodeClasse(nom);

    final existing = await db.query(
      'equipement',
      where: 'code_classe = ?',
      whereArgs: [codeClasse],
    );
    if (codeClasse == 'person') {
      throw const EquipementExistantException(
        '« person » est réservé à la détection de personne, choisissez un autre nom.',
      );
    }
    int idBase;
    if (existing.isNotEmpty) {
      final ligne = existing.first;
      if (ligne['personnalise'] == 0 || ligne['detectable'] == 1) {
        throw EquipementExistantException(
          '« ${ligne['nom_affiche']} » existe déjà (code $codeClasse). '
          'Choisissez un nom plus précis.',
        );
      }
      idBase = ligne['id'] as int;
      await db.update(
        'equipement',
        {
          'nom_affiche': nom.trim(),
          'icone': icone,
          'personnalise': 1,
          'detectable': 0,
        },
        where: 'id = ?',
        whereArgs: [idBase],
      );
    } else {
      idBase = await db.insert('equipement', {
        'code_classe': codeClasse,
        'nom_affiche': nom.trim(),
        'icone': icone,
        'personnalise': 1,
        'detectable': 0,
      });
    }

    return Equipement(
      id: codeClasse,
      idBase: idBase,
      nom: nom.trim(),
      icon: icone,
      isRequired: false,
      personnalise: true,
      detectable: false,
    );
  }

  /// Enregistre la photo avec son numéro dans le nom du fichier (ex: mask_photo_01.jpg)
  static Future<String> enregistrerPhotoCapture({
    required Equipement equipement,
    required String? sourceTempPath,
    required int numeroPhoto,
  }) async {
    final appDir = await getApplicationDocumentsDirectory();
    final datasetDir = Directory(p.join(appDir.path, 'datasets', equipement.id));
    if (!await datasetDir.exists()) {
      await datasetDir.create(recursive: true);
    }

    final numStr = numeroPhoto.toString().padLeft(2, '0');
    final fileName = '${equipement.id}_photo_$numStr.jpg';
    final destPath = p.join(datasetDir.path, fileName);

    if (sourceTempPath != null && File(sourceTempPath).existsSync()) {
      await File(sourceTempPath).copy(destPath);
    } else {
      await _genererImageSecours(destPath, '${equipement.id}_photo_$numStr');
    }

    if (!kIsWeb && equipement.idBase != null) {
      final db = await BaseDonnees.instance;
      await db.delete('photo_capture', where: 'chemin = ?', whereArgs: [destPath]);
      await db.insert('photo_capture', {
        'equipement_id': equipement.idBase,
        'chemin': destPath,
        'date_heure': DateTime.now().toIso8601String(),
        'exportee': 0,
      });
    }

    return destPath;
  }

  /// Retrouve sur le disque les photos déjà prises pour [equipement] :
  /// 20 emplacements, null quand la photo correspondante n'existe pas.
  static Future<List<String?>> chargerPhotosExistantes(Equipement equipement) async {
    final slots = List<String?>.filled(objectifPhotos, null);
    if (kIsWeb) return slots;

    final appDir = await getApplicationDocumentsDirectory();
    final dossier = p.join(appDir.path, 'datasets', equipement.id);
    for (int i = 0; i < objectifPhotos; i++) {
      final numStr = (i + 1).toString().padLeft(2, '0');
      final chemin = p.join(dossier, '${equipement.id}_photo_$numStr.jpg');
      if (await File(chemin).exists()) slots[i] = chemin;
    }
    return slots;
  }

  /// Supprime une photo du disque, du cache image et de SQLite
  static Future<void> supprimerPhotoCapture(String chemin) async {
    try {
      await FileImage(File(chemin)).evict();
      final file = File(chemin);
      if (await file.exists()) {
        await file.delete();
      }
      if (!kIsWeb) {
        final db = await BaseDonnees.instance;
        await db.delete('photo_capture', where: 'chemin = ?', whereArgs: [chemin]);
      }
    } catch (e) {
      debugPrint('Erreur suppression photo : $e');
    }
  }

  /// Charge les équipements personnalisés enregistrés en base SQLite
  static Future<List<Equipement>> chargerEquipementsPersonnalises() async {
    if (kIsWeb) return [];
    try {
      final db = await BaseDonnees.instance;
      final rows = await db.query(
        'equipement',
        where: 'personnalise = 1',
        orderBy: 'id ASC',
      );
      return rows.map((r) {
        return Equipement(
          id: r['code_classe'] as String,
          idBase: r['id'] as int,
          nom: r['nom_affiche'] as String,
          icon: (r['icone'] as String?) ?? '😷',
          isRequired: false,
          personnalise: true,
          detectable: (r['detectable'] as int) == 1,
        );
      }).toList();
    } catch (e) {
      debugPrint('Erreur lecture équipements personnalisés : $e');
      return [];
    }
  }

  /// Génère l'archive ZIP avec les 20 photos numérotées (images/mask_photo_01.jpg ... _20.jpg)
  static Future<String> exporterDatasetZip({
    required Equipement equipement,
    required List<String?> cheminsPhotos,
    required List<String> consignes,
  }) async {
    final archive = Archive();
    int totalExportees = 0;
    final List manifestPhotos = [];

    for (int i = 0; i < cheminsPhotos.length; i++) {
      final chemin = cheminsPhotos[i];
      if (chemin == null) continue;

      final file = File(chemin);
      if (await file.exists()) {
        final bytes = await file.readAsBytes();
        final numStr = (i + 1).toString().padLeft(2, '0');
        final fileName = '${equipement.id}_photo_$numStr.jpg';
        archive.addFile(ArchiveFile('images/$fileName', bytes.length, bytes));
        totalExportees++;

        manifestPhotos.add({
          'numero': i + 1,
          'fichier': 'images/$fileName',
          'consigne': i < consignes.length ? consignes[i] : '',
        });
      }
    }

    // classes.txt pour l'outil d'annotation (LabelImg / CVAT / Roboflow)
    final classesBytes = utf8.encode('${equipement.id}\n');
    archive.addFile(ArchiveFile('classes.txt', classesBytes.length, classesBytes));

    // Métadonnées JSON associant chaque numéro de photo à sa consigne
    final metadata = {
      'code_classe': equipement.id,
      'nom_affiche': equipement.nom,
      'icone': equipement.icon,
      'nombre_photos': totalExportees,
      'date_export': DateTime.now().toIso8601String(),
      'photos': manifestPhotos,
    };
    final metaBytes = utf8.encode(const JsonEncoder.withIndent('  ').convert(metadata));
    archive.addFile(ArchiveFile('dataset_info.json', metaBytes.length, metaBytes));

    final zipBytes = ZipEncoder().encode(archive);

    final appDir = await getApplicationDocumentsDirectory();
    final zipFileName = 'dataset_${equipement.id}_${DateTime.now().millisecondsSinceEpoch}.zip';
    final zipPath = p.join(appDir.path, zipFileName);
    await File(zipPath).writeAsBytes(zipBytes);

    // Copie directe dans Téléchargements Android pour récupération facile par câble USB
    try {
      final downloadDir = Directory('/storage/emulated/0/Download');
      if (await downloadDir.exists()) {
        await File(p.join(downloadDir.path, zipFileName)).writeAsBytes(zipBytes);
      }
    } catch (_) {}

    if (!kIsWeb && equipement.idBase != null) {
      final db = await BaseDonnees.instance;
      await db.update(
        'photo_capture',
        {'exportee': 1},
        where: 'equipement_id = ?',
        whereArgs: [equipement.idBase],
      );
    }

    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(zipPath)],
        text: 'Dataset EPI ($totalExportees photos) : ${equipement.nom} [${equipement.id}]',
      ),
    );

    return zipPath;
  }

  static Future<void> _genererImageSecours(String destPath, String texte) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder, const Rect.fromLTWH(0, 0, 640, 640));
    canvas.drawRect(const Rect.fromLTWH(0, 0, 640, 640), Paint()..color = const Color(0xFF263238));
    final tp = TextPainter(
      text: TextSpan(
        text: texte,
        style: const TextStyle(color: Colors.amber, fontSize: 30, fontWeight: FontWeight.bold),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset((640 - tp.width) / 2, (640 - tp.height) / 2));
    final img = await recorder.endRecording().toImage(640, 640);
    final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
    await File(destPath).writeAsBytes(bytes!.buffer.asUint8List());
  }
}