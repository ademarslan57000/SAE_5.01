import 'dart:ui';
import 'package:flutter_test/flutter_test.dart';
import 'package:projet/modele/detection.dart';
import 'package:projet/modele/equipement.dart';
import 'package:projet/service/decision_service.dart';

Detection _casque() => Detection(
      idEquipement: 'helmet',
      label: 'Casque',
      confidence: 0.9,
      boundingBox: const Rect.fromLTWH(0.1, 0.1, 0.3, 0.3),
    );

void main() {
  final requis = [Equipement(id: 'helmet', nom: 'Casque', icon: '🪖', isRequired: true)];

  group('StabilisateurDecision', () {
    test("valide un EPI vu sur 3 images sur 5", () {
      final stabilisateur = StabilisateurDecision(maxFrames: 5, minConfirmations: 3);

      stabilisateur.deciderStable([_casque()], requis);
      stabilisateur.deciderStable([_casque()], requis);
      expect(stabilisateur.deciderStable([], requis).accesAutorise, isFalse);

      expect(stabilisateur.deciderStable([_casque()], requis).accesAutorise, isTrue);
    });

    test("oublie la personne précédente après reinitialiser()", () {
      final stabilisateur = StabilisateurDecision(maxFrames: 5, minConfirmations: 3);
      for (int i = 0; i < 3; i++) {
        stabilisateur.deciderStable([_casque()], requis);
      }
      expect(stabilisateur.deciderStable([_casque()], requis).accesAutorise, isTrue);

      stabilisateur.reinitialiser();

      // La personne suivante n'a pas de casque : elle ne doit pas hériter de l'historique.
      expect(stabilisateur.deciderStable([], requis).accesAutorise, isFalse);
    });

    test("sans reinitialiser(), l'historique de la personne précédente persiste", () {
      final stabilisateur = StabilisateurDecision(maxFrames: 5, minConfirmations: 3);
      for (int i = 0; i < 3; i++) {
        stabilisateur.deciderStable([_casque()], requis);
      }

      expect(stabilisateur.deciderStable([], requis).accesAutorise, isTrue);
    });
  });
}
