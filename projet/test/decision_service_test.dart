import 'dart:ui';
import 'package:flutter_test/flutter_test.dart';
import 'package:projet/modele/decision.dart';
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

  group('etatPortique', () {
    final complet = ResultatDecision(detectes: {'helmet': _casque()}, manquants: const []);
    final incomplet = ResultatDecision(detectes: const {}, manquants: requis);

    EtatPortique etat(ResultatDecision? decision, {bool exploitable = true, List<Equipement>? exiges}) =>
        etatPortique(
          decision: decision,
          imageExploitable: exploitable,
          equipementsRequis: exiges ?? requis,
        );

    test("autorise si l'image est exploitable et que tous les EPI sont vus", () {
      expect(etat(complet), EtatPortique.accesAutorise);
    });

    test("refuse s'il manque un EPI", () {
      expect(etat(incomplet), EtatPortique.accesRefuse);
    });

    test("n'autorise pas un passage à plusieurs ou dans le noir, même si tous les EPI sont vus", () {
      // La décision seule dirait oui : c'est ce qui était enregistré avant la correction.
      expect(complet.accesAutorise, isTrue);
      expect(etat(complet, exploitable: false), EtatPortique.controleImpossible);
    });

    test("aucun contrôle avant la première image analysée", () {
      expect(etat(null), EtatPortique.controleImpossible);
    });

    test("aucun contrôle si aucun EPI n'est exigé", () {
      const vide = ResultatDecision(detectes: {}, manquants: []);
      expect(vide.accesAutorise, isTrue);
      expect(etat(vide, exiges: []), EtatPortique.controleImpossible);
    });
  });
}
