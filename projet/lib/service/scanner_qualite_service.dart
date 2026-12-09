import 'package:camera/camera.dart';
import '../modele/detection.dart';

enum TypeErreurScan {
  aucune,
  imageSombre,
  personneAbsente,
  plusieursPersonnes,
}

class DiagnosticScan {
  final TypeErreurScan erreur;
  final String titre;
  final String message;

  const DiagnosticScan({
    required this.erreur,
    this.titre = '',
    this.message = '',
  });

  bool get estValide => erreur == TypeErreurScan.aucune;
}

class ScannerQualiteService {
  /// Seuil de luminance moyenne (0 = noir complet, 255 = blanc)
  static const double seuilLuminositeMin = 45.0;

  /// Évalue la qualité de la frame et la présence d'une seule personne
  static DiagnosticScan analyser({
    CameraImage? cameraImage,
    required List<Detection> detections,
    required bool modeleDetectePersonne,
  }) {
    // 1. Vérification de la luminosité (plan Y = luminance directe en YUV420)
    if (cameraImage != null && cameraImage.planes.isNotEmpty) {
      final double luminosite = _calculerLuminositeMoyenne(cameraImage);
      if (luminosite < seuilLuminositeMin) {
        return const DiagnosticScan(
          erreur: TypeErreurScan.imageSombre,
          titre: 'Image trop sombre',
          message: 'Éclairage insuffisant. Allumez la lumière du portique ou rapprochez-vous.',
        );
      }
    }

    // 2. Comptage des personnes (si la classe 'person' est dans labels.txt)
    if (modeleDetectePersonne) {
      final personnes = detections.where((d) => d.idEquipement == 'person').toList();

      if (personnes.isEmpty) {
        return const DiagnosticScan(
          erreur: TypeErreurScan.personneAbsente,
          titre: 'Aucune personne détectée',
          message: 'Placez-vous face à la caméra dans le cadre du portique.',
        );
      }

      if (personnes.length > 1) {
        return DiagnosticScan(
          erreur: TypeErreurScan.plusieursPersonnes,
          titre: 'Plusieurs personnes détectées (${personnes.length})',
          message: 'Passage individuel obligatoire : une seule personne à la fois dans la zone.',
        );
      }
    } else if (detections.isEmpty) {
      // Repli si ton modèle n'a pas la classe 'person' et ne voit aucun EPI
      return const DiagnosticScan(
        erreur: TypeErreurScan.personneAbsente,
        titre: 'Aucune personne détectée',
        message: 'Placez-vous face à la caméra dans le cadre du portique.',
      );
    }

    return const DiagnosticScan(erreur: TypeErreurScan.aucune);
  }

  /// Échantillonne 1 pixel sur 16 du plan Y pour calculer la luminosité en < 0.2 ms
  static double _calculerLuminositeMoyenne(CameraImage image) {
    final bytes = image.planes[0].bytes;
    if (bytes.isEmpty) return 255.0;

    int somme = 0;
    int compteur = 0;
    for (int i = 0; i < bytes.length; i += 16) {
      somme += bytes[i];
      compteur++;
    }
    return compteur == 0 ? 255.0 : somme / compteur;
  }
}
