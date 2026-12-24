import 'package:flutter/material.dart';
import '../../modele/equipement.dart';
import '../../service/auth_service.dart';
import 'ajouter_equipement.dart';
import 'gestion_modele.dart';

class AdminConfigScreen extends StatefulWidget {
  final List<Equipement> equipements;
  final ValueChanged<List<Equipement>> onChanged;
  final VoidCallback? onModeleChange;

  const AdminConfigScreen({
    super.key,
    required this.equipements,
    required this.onChanged,
    this.onModeleChange,
  });

  @override
  State<AdminConfigScreen> createState() => _AdminConfigScreenState();
}

class _AdminConfigScreenState extends State<AdminConfigScreen> {
  bool get _estAdmin => AuthService.utilisateurCourant?.role == 'admin';

  void _toggleAll(bool value) {
    setState(() {
      for (var item in widget.equipements) {
        // Ne rend jamais obligatoire un équipement non détectable par l'IA
        item.isRequired = value ? item.detectable : false;
      }
    });
    widget.onChanged(widget.equipements);
  }

  Future<void> _ouvrirAjoutEquipement({Equipement? equipementExistant}) async {
    if (!_estAdmin) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Action réservée aux administrateurs.'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    final Equipement? nouvelEquipement = await Navigator.push<Equipement>(
      context,
      MaterialPageRoute(
        builder: (_) => AjouterEquipementScreen(equipementInitial: equipementExistant),
      ),
    );

    if (nouvelEquipement != null && mounted) {
      setState(() {
        final existeDeja = widget.equipements.any((e) => e.id == nouvelEquipement.id);
        if (!existeDeja) {
          widget.equipements.add(nouvelEquipement);
        }
      });
      widget.onChanged(widget.equipements);
    }
  }

  Future<void> _ouvrirGestionModele() async {
    if (!_estAdmin) return;

    final modifie = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => const GestionModeleScreen()),
    );

    if (modifie == true) {
      widget.onModeleChange?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    final int requiredCount =
        widget.equipements.where((e) => e.isRequired && e.detectable).length;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Configuration du Site'),
        actions: [
          if (_estAdmin)
            IconButton(
              icon: const Icon(Icons.memory),
              tooltip: 'Remplacer le modèle IA',
              onPressed: _ouvrirGestionModele,
            ),
          PopupMenuButton<String>(
            tooltip: 'Actions rapides',
            onSelected: (val) {
              if (val == 'all') _toggleAll(true);
              if (val == 'none') _toggleAll(false);
            },
            itemBuilder: (context) => const [
              PopupMenuItem(value: 'all', child: Text('Tout cocher (détectables)')),
              PopupMenuItem(value: 'none', child: Text('Tout décocher')),
            ],
          ),
        ],
      ),
      floatingActionButton: _estAdmin
          ? FloatingActionButton.extended(
              onPressed: () => _ouvrirAjoutEquipement(),
              backgroundColor: Colors.amber,
              foregroundColor: Colors.black,
              icon: const Icon(Icons.add_a_photo),
              label: const Text(
                'Ajouter un équipement',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
            )
          : null,
      body: ListView(
        padding: EdgeInsets.fromLTRB(16, 16, 16, _estAdmin ? 88 : 16),
        children: [
          Card(
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  const Icon(Icons.info_outline, color: Colors.amber),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      '$requiredCount équipement(s) obligatoire(s) configuré(s).',
                      style: const TextStyle(fontWeight: FontWeight.w500),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (!_estAdmin) ...[
            const SizedBox(height: 8),
            Card(
              color: Colors.orange.withValues(alpha: 0.15),
              child: const Padding(
                padding: EdgeInsets.all(12),
                child: Row(
                  children: [
                    Icon(Icons.lock_outline, color: Colors.orangeAccent),
                    SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Mode ouvrier : seul un administrateur peut ajouter des équipements ou changer le modèle IA.',
                        style: TextStyle(color: Colors.orangeAccent, fontSize: 13),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 12),
          ...widget.equipements.map((item) {
            final bool estDetectable = item.detectable;
            final bool estActif = estDetectable && item.isRequired;

            String sousTitre;
            if (!estDetectable) {
              sousTitre = item.personnalise
                  ? 'Non détectable par l\'IA • En attente de réentraînement'
                  : 'Non détectable par le modèle IA actuel';
            } else {
              sousTitre = estActif ? 'Obligatoire au portique' : 'Facultatif';
            }

            return Card(
              margin: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                children: [
                  SwitchListTile(
                    secondary: Text(item.icon, style: const TextStyle(fontSize: 24)),
                    title: Text(
                      item.nom,
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: estDetectable ? null : Colors.grey,
                      ),
                    ),
                    subtitle: Text(
                      sousTitre,
                      style: TextStyle(
                        color: !estDetectable
                            ? Colors.orangeAccent
                            : (estActif ? Colors.amber : Colors.grey),
                        fontSize: 12,
                      ),
                    ),
                    value: estActif,
                    onChanged: !estDetectable
                        ? null
                        : (val) {
                            setState(() {
                              item.isRequired = val;
                            });
                            widget.onChanged(widget.equipements);
                          },
                  ),
                  if (_estAdmin && item.personnalise && !estDetectable)
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton.icon(
                        onPressed: () => _ouvrirAjoutEquipement(equipementExistant: item),
                        icon: const Icon(Icons.add_a_photo, size: 18),
                        label: const Text('Reprendre / compléter la capture'),
                      ),
                    ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }
}
