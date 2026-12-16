import 'package:flutter_test/flutter_test.dart';
import 'package:projet/service/equipement_custom_service.dart';

void main() {
  group('genererCodeClasse', () {
    test("un nom commençant par 'casque' n'écrase plus le casque de chantier", () {
      expect(EquipementCustomService.genererCodeClasse('Casque anti-bruit'),
          'casque_anti_bruit');
    });

    test('les EPI de base ne sont jamais renvoyés', () {
      for (final nom in ['Gilet de pluie', 'Gants latex', 'Chaussures de ville', 'Lunettes solaires']) {
        expect(
          ['helmet', 'vest', 'gloves', 'boots', 'goggles'],
          isNot(contains(EquipementCustomService.genererCodeClasse(nom))),
        );
      }
    });

    test('masque et harnais gardent leur classe cible', () {
      expect(EquipementCustomService.genererCodeClasse('Masque respiratoire'), 'mask');
      expect(EquipementCustomService.genererCodeClasse('Harnais antichute'), 'harness');
    });
  });
}