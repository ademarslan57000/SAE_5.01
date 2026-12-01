import 'package:flutter/foundation.dart';
import 'base_donnees.dart';

enum PeriodeStats { aujourdhui, septJours, trenteJours, tout }

class StatEquipement {
  final String code;
  final String nom;
  final String icone;
  final int totalRequis;
  final int detectes;
  final int manquants;
  final double? confianceMoyenne;

  StatEquipement({
    required this.code,
    required this.nom,
    required this.icone,
    required this.totalRequis,
    required this.detectes,
    required this.manquants,
    this.confianceMoyenne,
  });

  double get tauxConformite => totalRequis == 0 ? 0.0 : detectes / totalRequis;
}

class StatJour {
  final String label;
  final int conformes;
  final int refuses;

  StatJour({required this.label, required this.conformes, required this.refuses});

  int get total => conformes + refuses;
}

class StatModele {
  final String version;
  final int total;
  final int conformes;

  StatModele({required this.version, required this.total, required this.conformes});

  double get taux => total == 0 ? 0.0 : conformes / total;
}

class ResumeStatistiques {
  final int totalScans;
  final int conformes;
  final int refuses;
  final List<StatEquipement> parEquipement;
  final List<StatJour> derniersSeptJours;
  final List<StatModele> parModele;

  ResumeStatistiques({
    required this.totalScans,
    required this.conformes,
    required this.refuses,
    required this.parEquipement,
    required this.derniersSeptJours,
    required this.parModele,
  });

  double get tauxConformite => totalScans == 0 ? 0.0 : conformes / totalScans;
}

class StatistiquesService {
  static Future<ResumeStatistiques> charger(PeriodeStats periode) async {
    if (kIsWeb) {
      return ResumeStatistiques(
        totalScans: 0,
        conformes: 0,
        refuses: 0,
        parEquipement: [],
        derniersSeptJours: [],
        parModele: [],
      );
    }

    final db = await BaseDonnees.instance;
    final String? dateDebut = _dateDebutIso(periode);
    final String whereDate = dateDebut != null ? 'WHERE s.date_heure >= ?' : '';
    final List<Object?> argsDate = dateDebut != null ? [dateDebut] : [];

    // 1. Totaux globaux
    final globalRows = await db.rawQuery('''
      SELECT
        COUNT(*) AS total,
        SUM(CASE WHEN autorise = 1 THEN 1 ELSE 0 END) AS conformes
      FROM scan s
      $whereDate
    ''', argsDate);

    final int total = (globalRows.first['total'] as num?)?.toInt() ?? 0;
    final int conformes = (globalRows.first['conformes'] as num?)?.toInt() ?? 0;
    final int refuses = total - conformes;

    // 2. Statistiques par EPI (triées par nombre de manquements décroissant)
    final epiRows = await db.rawQuery('''
      SELECT
        e.code_classe,
        e.nom_affiche,
        e.icone,
        COUNT(*) AS total_requis,
        SUM(CASE WHEN se.detecte = 1 THEN 1 ELSE 0 END) AS detectes,
        SUM(CASE WHEN se.detecte = 0 THEN 1 ELSE 0 END) AS manquants,
        AVG(CASE WHEN se.detecte = 1 THEN se.confiance ELSE NULL END) AS conf_moy
      FROM scan_equipement se
      INNER JOIN scan s ON s.id = se.scan_id
      INNER JOIN equipement e ON e.id = se.equipement_id
      $whereDate
      GROUP BY e.id
      ORDER BY manquants DESC, total_requis DESC
    ''', argsDate);

    final parEquipement = epiRows.map((r) {
      return StatEquipement(
        code: r['code_classe'] as String,
        nom: r['nom_affiche'] as String,
        icone: (r['icone'] as String?) ?? '🛡️',
        totalRequis: (r['total_requis'] as num?)?.toInt() ?? 0,
        detectes: (r['detectes'] as num?)?.toInt() ?? 0,
        manquants: (r['manquants'] as num?)?.toInt() ?? 0,
        confianceMoyenne: (r['conf_moy'] as num?)?.toDouble(),
      );
    }).toList();

    // 3. Répartition sur les 7 derniers jours
    final now = DateTime.now();
    final debut7j = DateTime(now.year, now.month, now.day).subtract(const Duration(days: 6));
    final jourRows = await db.rawQuery('''
      SELECT
        SUBSTR(date_heure, 1, 10) AS jour,
        SUM(CASE WHEN autorise = 1 THEN 1 ELSE 0 END) AS conformes,
        SUM(CASE WHEN autorise = 0 THEN 1 ELSE 0 END) AS refuses
      FROM scan
      WHERE date_heure >= ?
      GROUP BY jour
    ''', [debut7j.toIso8601String()]);

    final Map<String, Map<String, int>> mapJours = {};
    for (final r in jourRows) {
      mapJours[r['jour'] as String] = {
        'ok': (r['conformes'] as num?)?.toInt() ?? 0,
        'ko': (r['refuses'] as num?)?.toInt() ?? 0,
      };
    }

    const nomsJours = ['Lun', 'Mar', 'Mer', 'Jeu', 'Ven', 'Sam', 'Dim'];
    final List<StatJour> septJours = List.generate(7, (i) {
      final d = debut7j.add(Duration(days: i));
      final cle =
          '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
      final data = mapJours[cle];
      return StatJour(
        label: '${nomsJours[d.weekday - 1]}\n${d.day}/${d.month}',
        conformes: data?['ok'] ?? 0,
        refuses: data?['ko'] ?? 0,
      );
    });

    // 4. Répartition par version de modèle IA
    final modeleRows = await db.rawQuery('''
      SELECT
        version_modele,
        COUNT(*) AS total,
        SUM(CASE WHEN autorise = 1 THEN 1 ELSE 0 END) AS conformes
      FROM scan s
      $whereDate
      GROUP BY version_modele
      ORDER BY total DESC
    ''', argsDate);

    final parModele = modeleRows.map((r) {
      return StatModele(
        version: (r['version_modele'] as String?) ?? 'inconnu',
        total: (r['total'] as num?)?.toInt() ?? 0,
        conformes: (r['conformes'] as num?)?.toInt() ?? 0,
      );
    }).toList();

    return ResumeStatistiques(
      totalScans: total,
      conformes: conformes,
      refuses: refuses,
      parEquipement: parEquipement,
      derniersSeptJours: septJours,
      parModele: parModele,
    );
  }

  static String? _dateDebutIso(PeriodeStats periode) {
    final now = DateTime.now();
    final minuit = DateTime(now.year, now.month, now.day);
    switch (periode) {
      case PeriodeStats.aujourdhui:
        return minuit.toIso8601String();
      case PeriodeStats.septJours:
        return minuit.subtract(const Duration(days: 6)).toIso8601String();
      case PeriodeStats.trenteJours:
        return minuit.subtract(const Duration(days: 29)).toIso8601String();
      case PeriodeStats.tout:
        return null;
    }
  }
}