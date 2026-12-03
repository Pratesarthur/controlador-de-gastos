import 'package:finance_app/accounts_screen.dart';
import 'package:finance_app/card_brand.dart';
import 'package:finance_app/card_folder.dart';
import 'package:finance_app/store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final s = Store.i..startOffline();

  Future<void> open(WidgetTester tester, AccountsMode mode, {double width = 360, double height = 2400}) async {
    tester.view.physicalSize = Size(width * 3, height * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: AccountsScreen(mode: mode)));
    await tester.pumpAndSettle();
  }

  Future<void> frames(WidgetTester tester, int n) async {
    for (var i = 0; i < n; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(tester.takeException(), isNull);
    }
  }

  final number = find.byKey(const ValueKey('card-number'));
  final expiry = find.byKey(const ValueKey('card-expiry'));
  final day = find.byKey(const ValueKey('card-day'));

  test('bandeira, número e validade', () {
    expect(CardBrand.of('4242'), CardBrand.visa);
    expect(CardBrand.of('5555'), CardBrand.mastercard);
    expect(CardBrand.of('378'), CardBrand.amex);
    expect(CardBrand.of('636368'), CardBrand.elo);
    expect(CardBrand.amex.split('378282246310005'), ['3782', '822463', '10005']);
    expect(validCardNumber('4242424242424242'), isTrue);
    expect(validCardNumber('4242424242424241'), isFalse);
    final now = DateTime(2026, 12, 3);
    expect(expiryProblem('1226', now), isNull);
    expect(expiryProblem('1126', now), 'Este cartão está vencido');
    expect(expiryProblem('1327', now), 'Esse mês não existe');
  });

  testWidgets('novo cartão: digita, confirma e aparece na pilha', (tester) async {
    await open(tester, AccountsMode.cards);
    final before = s.cards.length;
    await tester.tap(find.text('+ Novo cartão'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), 'Nubank');
    await tester.enterText(find.byType(TextField).at(1), '1.500,50');

    await tester.enterText(number, '4242424242424241'); // wrong check digit
    await frames(tester, 30);
    expect(find.text('Esse número de cartão não parece certo'), findsOneWidget);
    expect(expiry, findsNothing);

    await tester.enterText(number, '5555555555554444');
    await frames(tester, 40);
    expect(number, findsNothing); // slid away
    await tester.enterText(expiry, '1299');
    await frames(tester, 20);
    await tester.enterText(day, '30');
    await tester.pump();
    await tester.tap(find.text('Confirmar'));
    await frames(tester, 5);
    expect(s.cards.length, before); // 30 is not a valid closing day

    await tester.enterText(day, '7');
    await tester.pump();
    await tester.tap(find.text('Confirmar'));
    await frames(tester, 20);
    expect(find.text('Salvando'), findsOneWidget);
    await frames(tester, 70);
    expect(find.text('Cartão adicionado'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();

    final c = s.cards.last;
    expect([c.name, c.limit, c.closingDay, c.brand, c.last4, c.expiry],
        ['Nubank', 1500.5, 7, 'mastercard', '4444', '12/99']);
    expect(find.byType(CardFolder), findsNWidgets(before + 1));
  });

  testWidgets('cartão de exemplo preenche tudo sozinho', (tester) async {
    await open(tester, AccountsMode.cards);
    await tester.tap(find.text('+ Novo cartão'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), 'Teste');
    await tester.tap(find.text('Usar cartão de exemplo'));
    await frames(tester, 140);
    expect(tester.widget<TextField>(day).controller!.text, '10');
    await tester.tap(find.text('Confirmar'));
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(s.cards.last.last4, '4242');
  });

  for (final width in [320.0, 412.0]) {
    testWidgets('pasta do cartão abre, fecha e mostra o limite (largura $width)', (tester) async {
      await open(tester, AccountsMode.cards, width: width);
      expect(find.text(r'R$ 8.000,00'), findsNothing);
      await tester.tap(find.byIcon(Icons.visibility_outlined).first);
      await frames(tester, 40);
      expect(find.byIcon(Icons.visibility_off_outlined), findsOneWidget);
      final closed = find.bySemanticsLabel(RegExp('^Abrir Cartão Platinum'));
      final opened = find.bySemanticsLabel(RegExp('^Fechar Cartão Platinum'));
      final semantics = tester.ensureSemantics();
      await tester.pump();
      expect(closed, findsOneWidget);
      await tester.tap(find.byType(CardFolder).first);
      await frames(tester, 40);
      expect(opened, findsOneWidget);
      await tester.tap(find.byType(CardFolder).first);
      await frames(tester, 40);
      expect(closed, findsOneWidget);
      semantics.dispose();
    });
  }

  testWidgets('botão Salvar: carrega, mostra Salvo! e fecha', (tester) async {
    await open(tester, AccountsMode.accounts, height: 800);
    final before = s.accounts.length;
    await tester.tap(find.text('+ Nova conta'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Salvar'));
    await frames(tester, 10);
    expect(find.text('Confira os campos acima'), findsOneWidget);

    await tester.enterText(find.byType(TextField).at(0), 'Banco novo');
    await tester.tap(find.text('Salvar'));
    await frames(tester, 30);
    expect(tester.getSize(find.byType(CustomPaint).last).width, lessThan(60));
    await frames(tester, 100);
    expect(s.accounts.length, before + 1); // saved once
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('Salvar'), findsNothing);
  });
}
