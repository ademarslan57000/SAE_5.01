import 'dart:math';
import 'package:flutter/material.dart';
import '../../service/statistiques_services.dart';

class StatistiquesScreen extends StatefulWidget {
  const StatistiquesScreen({super.key});

  @override
  State<StatistiquesScreen> createState() => _StatistiquesScreenState();
}

class _StatistiquesScreenState extends State<StatistiquesScreen> {
  PeriodeStats _periode = PeriodeStats.septJours;
  ResumeStatistiques? _stats;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _charger();
  }

  Future<void> _charger() async {
    setState(() => _loading = true);
    final res = await StatistiquesService.charger(_periode);
    if (mounted) {
      setState(() {
        _stats = res;
        _loading = false;
      });
    }
  }

  String _libellePeriode(PeriodeStats p) {
    switch (p) {
      case PeriodeStats.aujourdhui:
        return "Aujourd'hui";
      case PeriodeStats.septJours:
        return '7 jours';
      case PeriodeStats.trenteJours:
        return '30 jours';
      case PeriodeStats.tout:
        return 'Tout';
    }
  }

  @override
  Widget build(BuildContext context) {
    final stats = _stats;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Statistiques du Portique'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Actualiser',
            onPressed: _charger,
          ),
        ],
      ),
      body: Column(
        children: [
          // Filtres de période
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Row(
              children: PeriodeStats.values.map((p) {
                final selected = p == _periode;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(_libellePeriode(p)),
                    selected: selected,
                    selectedColor: Colors.amber,
                    labelStyle: TextStyle(
                      color: selected ? Colors.black : null,
                      fontWeight: FontWeight.bold,
                    ),
                    onSelected: (_) {
                      setState(() => _periode = p);
                      _charger();
                    },
                  ),
                );
              }).toList(),
            ),
          ),

          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : (stats == null || stats.totalScans == 0)
                    ? const Center(
                        child: Padding(
                          padding: EdgeInsets.all(24),
                          child: Text(
                            'Aucun contrôle enregistré sur cette période.\nValidez des passages depuis le scanner pour voir les statistiques.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: Colors.grey),
                          ),
                        ),
                      )
                    : RefreshIndicator(
                        onRefresh: _charger,
                        child: ListView(
                          padding: const EdgeInsets.all(16),
                          children: [
                            _buildCarteGlobale(stats),
                            const SizedBox(height: 16),
                            if (stats.derniersSeptJours.isNotEmpty) ...[
                              _buildGraphiqueSeptJours(stats.derniersSeptJours),
                              const SizedBox(height: 16),
                            ],
                            if (stats.parEquipement.isNotEmpty) ...[
                              _buildCarteEquipements(stats.parEquipement),
                              const SizedBox(height: 16),
                            ],
                            if (stats.parModele.isNotEmpty)
                              _buildCarteModeles(stats.parModele),
                          ],
                        ),
                      ),
          ),
        ],
      ),
    );
  }

  Widget _buildCarteGlobale(ResumeStatistiques stats) {
    final int pourcent = (stats.tauxConformite * 100).round();
    final Color couleurTaux =
        pourcent >= 80 ? Colors.greenAccent : (pourcent >= 50 ? Colors.amber : Colors.redAccent);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            SizedBox(
              width: 92,
              height: 92,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  CircularProgressIndicator(
                    value: stats.tauxConformite,
                    strokeWidth: 9,
                    backgroundColor: Colors.white12,
                    color: couleurTaux,
                  ),
                  Center(
                    child: Text(
                      '$pourcent%',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                        color: couleurTaux,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 20),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Taux de conformité',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 10),
                  _ligneKpi('Contrôles effectués', '${stats.totalScans}', Colors.blueAccent),
                  const SizedBox(height: 4),
                  _ligneKpi('Passages autorisés', '${stats.conformes}', Colors.greenAccent),
                  const SizedBox(height: 4),
                  _ligneKpi('Passages refusés', '${stats.refuses}', Colors.redAccent),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _ligneKpi(String label, String valeur, Color couleur) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: const TextStyle(fontSize: 13, color: Colors.white70)),
        Text(
          valeur,
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: couleur),
        ),
      ],
    );
  }

  Widget _buildGraphiqueSeptJours(List<StatJour> jours) {
    final int maxVal = jours.fold<int>(1, (m, j) => max(m, j.total));

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Activité des 7 derniers jours',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 16),
            SizedBox(
              height: 150,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: jours.map((j) {
                  final double hauteurTotale = maxVal > 0 ? (j.total / maxVal) * 95 : 0;
                  final double hauteurOk =
                      j.total > 0 ? hauteurTotale * (j.conformes / j.total) : 0;
                  final double hauteurKo = hauteurTotale - hauteurOk;

                  return Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        if (j.total > 0)
                          Text('${j.total}', style: const TextStyle(fontSize: 11)),
                        const SizedBox(height: 4),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(5),
                          child: SizedBox(
                            width: 20,
                            child: Column(
                              children: [
                                if (hauteurKo > 0)
                                  Container(height: hauteurKo, color: Colors.redAccent),
                                if (hauteurOk > 0)
                                  Container(height: hauteurOk, color: Colors.greenAccent),
                                if (j.total == 0)
                                  Container(height: 4, color: Colors.white12),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          j.label,
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 10, color: Colors.white70),
                        ),
                      ],
                    ),
                  );
                }).toList(),
              ),
            ),
            const SizedBox(height: 10),
            const Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.square, size: 12, color: Colors.greenAccent),
                SizedBox(width: 4),
                Text('Conformes', style: TextStyle(fontSize: 11)),
                SizedBox(width: 16),
                Icon(Icons.square, size: 12, color: Colors.redAccent),
                SizedBox(width: 4),
                Text('Refusés', style: TextStyle(fontSize: 11)),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCarteEquipements(List<StatEquipement> liste) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Conformité par équipement (manquements en tête)',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            ...liste.map((epi) {
              final pct = (epi.tauxConformite * 100).round();
              final confText = epi.confianceMoyenne != null
                  ? ' • Confiance IA ${(epi.confianceMoyenne! * 100).round()}%'
                  : '';

              return Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          '${epi.icone} ${epi.nom}',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        Text(
                          '$pct% (${epi.manquants} oubli${epi.manquants > 1 ? 's' : ''})',
                          style: TextStyle(
                            fontSize: 12,
                            color: epi.manquants > 0 ? Colors.orangeAccent : Colors.greenAccent,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(5),
                      child: LinearProgressIndicator(
                        value: epi.tauxConformite,
                        minHeight: 7,
                        backgroundColor: Colors.white12,
                        color: pct >= 80 ? Colors.greenAccent : Colors.orangeAccent,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${epi.detectes}/${epi.totalRequis} détecté(s)$confText',
                      style: const TextStyle(fontSize: 11, color: Colors.white60),
                    ),
                  ],
                ),
              );
            }),
          ],
        ),
      ),
    );
  }

  Widget _buildCarteModeles(List<StatModele> modeles) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Contrôles par version de modèle IA',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            ...modeles.map((m) {
              return ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.memory, color: Colors.amber, size: 20),
                title: Text(m.version),
                subtitle: Text('${m.total} contrôle(s)'),
                trailing: Text(
                  '${(m.taux * 100).round()}% conformes',
                  style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.greenAccent),
                ),
              );
            }),
          ],
        ),
      ),
    );
  }
}