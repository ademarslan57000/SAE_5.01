import 'package:flutter_test/flutter_test.dart';
import 'package:projet/main.dart';

void main() {
  testWidgets("L'application démarre sur l'écran de connexion", (WidgetTester tester) async {
    await tester.pumpWidget(const EPISafetyApp());
    // Laisse le temps au chargement des comptes (repli sur les comptes par défaut sans base).
    await tester.pump(const Duration(seconds: 4));

    expect(find.text('Portique de Sécurité EPI'), findsOneWidget);
    expect(find.text('Connexion'), findsOneWidget);
    expect(find.text('Se connecter'), findsOneWidget);
  });
}
