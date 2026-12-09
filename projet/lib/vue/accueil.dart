import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'navigation.dart';
import '../modele/utilisateur.dart';
import '../service/auth_service.dart';

class AccueilScreen extends StatefulWidget {
  const AccueilScreen({super.key});

  @override
  State<AccueilScreen> createState() => _AccueilScreenState();
}

class _AccueilScreenState extends State<AccueilScreen> {
  bool _modeInscription = false;

  List<Utilisateur> _comptes = [];
  Utilisateur? _compteSelectionne;
  final TextEditingController _pinLoginController = TextEditingController();
  String? _errorLogin;
  bool _isLoading = true;

  final _formInscriptionKey = GlobalKey<FormState>();
  final TextEditingController _nomController = TextEditingController();
  final TextEditingController _prenomController = TextEditingController();
  final TextEditingController _pinRegisterController = TextEditingController();
  final TextEditingController _pinAdminController = TextEditingController();
  String _roleSelectionne = 'ouvrier';

  @override
  void initState() {
    super.initState();
    _chargerComptesRobustes();
  }

  Future<void> _chargerComptesRobustes({String? nomASelectionner}) async {
    setState(() => _isLoading = true);

    try {
      if (kIsWeb) {
        if (_comptes.isEmpty) {
          _comptes = [
            Utilisateur(id: 1, nom: 'Admin', prenom: 'Super', role: 'admin', pin: '1234'),
            Utilisateur(id: 2, nom: 'Dupont', prenom: 'Jean', role: 'ouvrier', pin: '0000'),
          ];
        }
      } else {
        final comptes = await AuthService.getComptes().timeout(
          const Duration(seconds: 3),
          onTimeout: () {
            debugPrint("Timeout de la base de données");
            return [
              Utilisateur(id: 1, nom: 'Admin', prenom: 'Super', role: 'admin', pin: '1234'),
              Utilisateur(id: 2, nom: 'Dupont', prenom: 'Jean', role: 'ouvrier', pin: '0000'),
            ];
          },
        );
        _comptes = comptes;
      }
    } catch (e) {
      debugPrint("Erreur BDD au démarrage : $e");
      _comptes = [
        Utilisateur(id: 1, nom: 'Admin', prenom: 'Super', role: 'admin', pin: '1234'),
        Utilisateur(id: 2, nom: 'Dupont', prenom: 'Jean', role: 'ouvrier', pin: '0000'),
      ];
    } finally {
      if (mounted) {
        setState(() {
          if (_comptes.isNotEmpty) {
            if (nomASelectionner != null) {
              _compteSelectionne = _comptes.lastWhere(
                (u) => u.nomComplet.toLowerCase() == nomASelectionner.toLowerCase(),
                orElse: () => _comptes.last,
              );
            } else {
              _compteSelectionne = _comptes.first;
            }
          }
          _isLoading = false;
        });
      }
    }
  }

  void _seConnecter() {
    if (_compteSelectionne == null) return;

    if (_pinLoginController.text.trim() == _compteSelectionne!.pin) {
      AuthService.utilisateurCourant = _compteSelectionne;
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (context) => const NavigationScreen()),
      );
    } else {
      setState(() => _errorLogin = "Code PIN incorrect pour ${_compteSelectionne!.nomComplet}.");
    }
  }

  Future<void> _sInscrire() async {
    if (_formInscriptionKey.currentState!.validate()) {
      setState(() => _isLoading = true);

      final nomSaisi = _nomController.text.trim();
      final prenomSaisi = _prenomController.text.trim();
      final pinSaisi = _pinRegisterController.text.trim();
      final nomCompletCree = '$prenomSaisi $nomSaisi';

      try {
        if (kIsWeb) {
          _comptes.add(
            Utilisateur(
              id: _comptes.length + 1,
              nom: nomSaisi,
              prenom: prenomSaisi,
              role: _roleSelectionne,
              pin: pinSaisi,
            ),
          );
        } else {
          await AuthService.inscrireUtilisateur(
            nom: nomSaisi,
            prenom: prenomSaisi,
            role: _roleSelectionne,
            pin: pinSaisi,
            pinAdminAutorisation: _pinAdminController.text,
          );
        }

        _nomController.clear();
        _prenomController.clear();
        _pinRegisterController.clear();
        _pinAdminController.clear();
        _roleSelectionne = 'ouvrier';
        _pinLoginController.clear();

        await _chargerComptesRobustes(nomASelectionner: nomCompletCree);

        setState(() {
          _modeInscription = false;
          _errorLogin = null;
        });

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Compte $nomCompletCree ($_roleSelectionne) créé et sélectionné !'),
              backgroundColor: Colors.green,
            ),
          );
        }
      } catch (e) {
        debugPrint("Erreur inscription : $e");
        if (mounted) {
          setState(() => _isLoading = false);
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text("Impossible de créer le compte (autorisation administrateur refusée ?)."),
              backgroundColor: Colors.red,
            ),
          );
        }
      }
    }
  }

  @override
  void dispose() {
    _pinLoginController.dispose();
    _nomController.dispose();
    _prenomController.dispose();
    _pinRegisterController.dispose();
    _pinAdminController.dispose();
    super.dispose();
  }

  Widget _buildFormulaireConnexion() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Connexion',
          style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 24),
        DropdownButtonFormField<Utilisateur>(
          decoration: InputDecoration(
            labelText: 'Sélectionner votre profil',
            prefixIcon: const Icon(Icons.person),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          ),
          value: _compteSelectionne,
          items: _comptes.map((Utilisateur u) {
            return DropdownMenuItem<Utilisateur>(
              value: u,
              child: Text('${u.nomComplet} (${u.role})'),
            );
          }).toList(),
          onChanged: (Utilisateur? nvCompte) {
            setState(() {
              _compteSelectionne = nvCompte;
              _pinLoginController.clear();
              _errorLogin = null;
            });
          },
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _pinLoginController,
          obscureText: true,
          keyboardType: TextInputType.number,
          maxLength: 4,
          onSubmitted: (_) => _seConnecter(),
          decoration: InputDecoration(
            labelText: 'Code PIN à 4 chiffres',
            prefixIcon: const Icon(Icons.lock),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            errorText: _errorLogin,
            counterText: "",
          ),
        ),
        const SizedBox(height: 24),
        SizedBox(
          height: 50,
          child: ElevatedButton.icon(
            onPressed: _seConnecter,
            icon: const Icon(Icons.login),
            label: const Text(
              'Se connecter',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.primary,
              foregroundColor: Theme.of(context).colorScheme.onPrimary,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
        ),
        const SizedBox(height: 16),
        TextButton(
          onPressed: () => setState(() {
            _errorLogin = null;
            _modeInscription = true;
          }),
          child: const Text("Pas encore de compte ? S'inscrire"),
        ),
      ],
    );
  }

  Widget _buildFormulaireInscription() {
    return Form(
      key: _formInscriptionKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Créer un compte',
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 24),
          Row(
            children: [
              Expanded(
                child: TextFormField(
                  controller: _prenomController,
                  decoration: InputDecoration(
                    labelText: 'Prénom',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  validator: (val) => val == null || val.trim().isEmpty ? 'Requis' : null,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextFormField(
                  controller: _nomController,
                  decoration: InputDecoration(
                    labelText: 'Nom',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  validator: (val) => val == null || val.trim().isEmpty ? 'Requis' : null,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(
            decoration: InputDecoration(
              labelText: 'Rôle',
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            ),
            value: _roleSelectionne,
            items: const [
              DropdownMenuItem(value: 'ouvrier', child: Text('Ouvrier')),
              DropdownMenuItem(value: 'admin', child: Text('Administrateur / Chef')),
            ],
            onChanged: (val) => setState(() {
              _roleSelectionne = val!;
              _pinAdminController.clear();
            }),
          ),
          // Créer un administrateur exige le PIN d'un administrateur existant
          if (_roleSelectionne == 'admin') ...[
            const SizedBox(height: 16),
            TextFormField(
              controller: _pinAdminController,
              obscureText: true,
              keyboardType: TextInputType.number,
              maxLength: 4,
              decoration: InputDecoration(
                labelText: "PIN d'un administrateur existant",
                helperText: 'Nécessaire pour créer un compte administrateur',
                prefixIcon: const Icon(Icons.admin_panel_settings),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                counterText: "",
              ),
              validator: (val) => AuthService.pinAdminValide(_comptes, val ?? '')
                  ? null
                  : 'PIN administrateur incorrect',
            ),
          ],
          const SizedBox(height: 16),
          TextFormField(
            controller: _pinRegisterController,
            obscureText: true,
            keyboardType: TextInputType.number,
            maxLength: 4,
            decoration: InputDecoration(
              labelText: 'Créer un code PIN (4 chiffres)',
              prefixIcon: const Icon(Icons.password),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              counterText: "",
            ),
            validator: (val) => val == null || val.trim().length != 4 ? '4 chiffres requis' : null,
          ),
          const SizedBox(height: 24),
          SizedBox(
            height: 50,
            child: ElevatedButton.icon(
              onPressed: _sInscrire,
              icon: const Icon(Icons.person_add),
              label: const Text(
                "S'inscrire",
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.green,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ),
          const SizedBox(height: 16),
          TextButton(
            onPressed: () => setState(() => _modeInscription = false),
            child: const Text("Annuler et retourner à la connexion"),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).colorScheme.surface,
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.security, size: 70, color: Theme.of(context).colorScheme.primary),
              const SizedBox(height: 16),
              Text(
                'Portique de Sécurité EPI',
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.primaryContainer.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.5),
                  ),
                ),
                child: Text(
                  'Modèle v2 (TFLite) intégré',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.primary,
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                  ),
                ),
              ),
              const SizedBox(height: 32),
              Card(
                elevation: 6,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                child: Padding(
                  padding: const EdgeInsets.all(20.0),
                  child: _isLoading
                      ? const Center(
                          child: Padding(
                            padding: EdgeInsets.all(32.0),
                            child: CircularProgressIndicator(),
                          ),
                        )
                      : (_modeInscription ? _buildFormulaireInscription() : _buildFormulaireConnexion()),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}