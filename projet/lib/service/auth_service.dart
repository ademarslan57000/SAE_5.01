import 'dart:convert';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import '../modele/utilisateur.dart';
import 'base_donnees.dart';

class AuthService {
  static Utilisateur? utilisateurCourant;

  /// Génère un sel aléatoire de 16 octets en hexadécimal
  static String _genererSel() {
    final rng = Random.secure();
    final bytes = List<int>.generate(16, (_) => rng.nextInt(256));
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  static String hacherPin(String pin, {String? sel}) {
    final salt = sel ?? _genererSel();
    final digest = sha256.convert(utf8.encode('$salt:${pin.trim()}')).toString();
    return 'sha256\$$salt\$$digest';
  }

  /// Vérifie un PIN saisi contre la valeur stockée (hashée ou ancien format en clair)
  static bool verifierPin(String pinSaisi, String pinStocke) {
    final pinPropre = pinSaisi.trim();
    if (pinStocke.startsWith('sha256\$')) {
      final parts = pinStocke.split('\$');
      if (parts.length != 3) return false;
      final salt = parts[1];
      return hacherPin(pinPropre, sel: salt) == pinStocke;
    }
    return pinPropre == pinStocke;
  }

  static Future<List<Utilisateur>> getComptes() async {
    final db = await BaseDonnees.instance;

    try {
      await db.execute('''
        CREATE TABLE IF NOT EXISTS utilisateur (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          nom TEXT NOT NULL,
          prenom TEXT NOT NULL,
          role TEXT NOT NULL,
          equipe_id INTEGER,
          pin_hash TEXT,
          actif INTEGER NOT NULL DEFAULT 1
        )
      ''');

      var res = await db.query('utilisateur', where: 'actif = 1');

      if (res.isEmpty) {
        await db.insert('utilisateur', {
          'nom': 'Admin',
          'prenom': 'Super',
          'role': 'admin',
          'pin_hash': hacherPin('1234'),
          'actif': 1,
        });
        await db.insert('utilisateur', {
          'nom': 'Dupont',
          'prenom': 'Jean',
          'role': 'ouvrier',
          'pin_hash': hacherPin('0000'),
          'actif': 1,
        });
        res = await db.query('utilisateur', where: 'actif = 1');
      }

      return res.map((m) => Utilisateur.fromMap(m)).toList();
    } catch (e) {
      debugPrint("Erreur BDD : $e");
      return [
        Utilisateur(
          id: 1,
          nom: 'Admin',
          prenom: 'Super',
          role: 'admin',
          pin: hacherPin('1234'),
        ),
      ];
    }
  }

  /// Retourne l'utilisateur actif du rôle donné correspondant au prénom, au nom
  /// (sans tenir compte de la casse ni des espaces autour) et au PIN, sinon null.
  /// Migre automatiquement un ancien PIN en clair vers SHA-256 salé.
  static Future<Utilisateur?> connecterParIdentite({
    required String prenom,
    required String nom,
    required String pin,
    required String role,
  }) async {
    String norm(String t) => t.trim().toLowerCase();
    final comptes = await getComptes();

    for (final c in comptes) {
      if (c.role == role &&
          norm(c.prenom) == norm(prenom) &&
          norm(c.nom) == norm(nom) &&
          verifierPin(pin, c.pin)) {
        // Migration transparente si l'ancien PIN était encore en clair
        if (!c.pin.startsWith('sha256\$')) {
          final nouveauHash = hacherPin(pin);
          final db = await BaseDonnees.instance;
          await db.update(
            'utilisateur',
            {'pin_hash': nouveauHash},
            where: 'id = ?',
            whereArgs: [c.id],
          );
          return Utilisateur(
            id: c.id,
            nom: c.nom,
            prenom: c.prenom,
            role: c.role,
            pin: nouveauHash,
          );
        }
        return c;
      }
    }
    return null;
  }

  /// Vrai si [pin] est celui d'un administrateur actif de [comptes].
  static bool pinAdminValide(List<Utilisateur> comptes, String pin) {
    return comptes.any((c) => c.role == 'admin' && verifierPin(pin, c.pin));
  }

  /// Crée un compte. Un compte 'admin' ne peut être créé qu'avec le PIN d'un
  /// administrateur existant ([pinAdminAutorisation]) ; sinon une exception est levée.
  static Future<void> inscrireUtilisateur({
    required String nom,
    required String prenom,
    required String role,
    required String pin,
    String? pinAdminAutorisation,
  }) async {
    if (role == 'admin') {
      final comptes = await getComptes();
      if (!pinAdminValide(comptes, pinAdminAutorisation ?? '')) {
        throw Exception("Création d'un administrateur non autorisée.");
      }
    }
    final db = await BaseDonnees.instance;
    await db.insert('utilisateur', {
      'nom': nom.trim(),
      'prenom': prenom.trim(),
      'role': role, // 'ouvrier' ou 'admin'
      'pin_hash': hacherPin(pin),
      'actif': 1,
    });
  }
}
