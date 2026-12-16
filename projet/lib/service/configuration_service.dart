import 'package:flutter/foundation.dart';
import '../modele/equipement.dart';
import 'base_donnees.dart';

class ConfigurationService {
  static const int chantierId = 1;

  static const Set<String> obligatoiresParDefaut = {'helmet', 'vest', 'boots'};

  static Future<Set<String>> chargerCodesObligatoires() async {
    if (kIsWeb) return obligatoiresParDefaut;
    final db = await BaseDonnees.instance;
    final rows = await db.rawQuery('''
      SELECT e.code_classe
      FROM chantier_equipement ce
      INNER JOIN equipement e ON e.id = ce.equipement_id
      WHERE ce.chantier_id = ?
    ''', [chantierId]);
    return rows.map((r) => r['code_classe'] as String).toSet();
  }

  static Future<void> enregistrerObligatoires(List<Equipement> equipements) async {
    if (kIsWeb) return;
    final db = await BaseDonnees.instance;
    await db.transaction((txn) async {
      await txn.delete('chantier_equipement',
          where: 'chantier_id = ?', whereArgs: [chantierId]);

      for (final e in equipements.where((e) => e.isRequired)) {
        final rows = await txn.query('equipement',
            columns: ['id'], where: 'code_classe = ?', whereArgs: [e.id], limit: 1);

        final int idEquipement = rows.isNotEmpty
            ? rows.first['id'] as int
            : await txn.insert('equipement', {
                'code_classe': e.id,
                'nom_affiche': e.nom,
                'icone': e.icon,
                'personnalise': e.personnalise ? 1 : 0,
                'detectable': e.detectable ? 1 : 0,
              });

        await txn.insert('chantier_equipement', {
          'chantier_id': chantierId,
          'equipement_id': idEquipement,
        });
      }
    });
  }
}