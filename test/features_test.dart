import 'package:finance_app/add_sheet.dart';
import 'package:finance_app/analytics_extra.dart';
import 'package:finance_app/calendar_sheet.dart';
import 'package:finance_app/main.dart';
import 'package:finance_app/month_picker.dart';
import 'package:finance_app/store.dart';
import 'package:finance_app/success_overlay.dart';
import 'package:finance_app/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:finance_app/goal_sheet.dart';
import 'package:finance_app/theme.dart';

void main() {
  final s = Store.i..startOffline();
  final start = DateTime(2040, 1, 15);

  test('recorrente repete o mesmo valor por até 120 meses', () {
    s.add(title: 'Academia', categoryId: 'saude', subId: 'academia', amount: 99.9, kind: Kind.expense, date: start, accountId: 'cc', installments: 120, recurring: true);
    final all = [for (var k = 0; k < 120; k++) ...s.monthItemsFor(addMonths(start, k)).where((t) => t.title == 'Academia')];
    expect(all.length, 120);
    expect(all.every((t) => t.amount == 99.9 && t.recurring && !t.isInstallment), isTrue);
  });

  test('editar e excluir "esta e as próximas"', () {
    s.add(title: 'Plano', categoryId: 'assinaturas', amount: 50, kind: Kind.expense, date: start, accountId: 'cc', installments: 6, recurring: true);
    List<Txn> items() => [for (var k = 0; k < 6; k++) ...s.monthItemsFor(addMonths(start, k)).where((t) => t.title.startsWith('Plano'))];
    final third = items()[2];
    s.update(third.copyWith(title: 'Plano Pro', amount: 70), following: true);
    expect(items().map((t) => t.amount), [50, 50, 70, 70, 70, 70]);
    s.remove(items()[4], following: true);
    expect(items().length, 4);
    s.remove(items().first);
    expect(items().length, 3);
  });

  test('parcelas viram planos com progresso', () {
    final p = s.plans.firstWhere((p) => p.title == 'Notebook');
    expect(p.count, 10);
    expect(p.paidCount, greaterThanOrEqualTo(3));
    expect(p.total, closeTo(4200, 0.01));
    expect(s.installmentHorizon(), isNotEmpty);
  });

  testWidgets('telas novas renderizam sem overflow', (tester) async {
    tester.view.physicalSize = const Size(1080, 2200);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const FinanceApp());
    await tester.pump(const Duration(seconds: 2));

    await tester.tap(find.text('Análises'));
    await tester.pump(const Duration(seconds: 2));
    await tester.tap(find.text('Parcelas'));
    await tester.pump(const Duration(seconds: 2));
    expect(find.byType(InstallmentsTab), findsOneWidget);
    await tester.tap(find.text('Categorias'));
    await tester.pump(const Duration(seconds: 2));
    expect(find.byType(CategoriesTab), findsOneWidget);
    await tester.tap(find.text('Subcategorias'));
    await tester.pump(const Duration(seconds: 2));
    await tester.tap(find.text('Receitas').first);
    await tester.pump(const Duration(seconds: 2));

    await tester.tap(find.text('Transações'));
    await tester.pump(const Duration(seconds: 2));
    await tester.tap(find.byIcon(Icons.filter_list_rounded));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Filtrar transações'), findsOneWidget);
    expect(find.byIcon(Icons.notifications_none_rounded), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('calendário não estoura durante a troca de mês', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (c) => Scaffold(
      body: TextButton(onPressed: () => showCalendarSheet(c, DateTime(2026, 1, 15)), child: const Text('cal')),
    ))));
    await tester.tap(find.text('cal'));
    await tester.pumpAndSettle();
    for (final icon in [Icons.chevron_right_rounded, Icons.chevron_left_rounded]) {
      for (var m = 0; m < 14; m++) {
        await tester.tap(find.byIcon(icon));
        for (var f = 0; f < 15; f++) {
          await tester.pump(const Duration(milliseconds: 16));
          expect(tester.takeException(), isNull);
        }
      }
    }
  });

  testWidgets('confirmação em tela cheia aparece e fecha sozinha', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (c) => Scaffold(
      body: TextButton(onPressed: () => showSuccess(c, 'Senha alterada'), child: const Text('ok')),
    ))));
    await tester.tap(find.text('ok'));
    for (var f = 0; f < 60; f++) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(tester.takeException(), isNull);
    }
    expect(find.text('Senha alterada'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.text('Senha alterada'), findsNothing);
    expect(find.text('ok'), findsOneWidget);
  });

  testWidgets('tela inicial mostra os centavos dos gastos', (tester) async {
    final now = DateTime.now();
    s.add(title: 'Bala', categoryId: 'compras', amount: 0.5, kind: Kind.expense,
        date: DateTime(now.year, now.month, now.day), accountId: 'card1', isCard: true);
    s.setMonth(now);
    tester.view.physicalSize = const Size(1080, 6000);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const FinanceApp());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Início').last); // the app remembers the last tab used
    await tester.pumpAndSettle();
    // the month's expenses card and the middle of the chart
    expect(find.text(brl(s.expense), findRichText: true), findsAtLeastNWidgets(2));
  });

  testWidgets('calendário e seletor de mês sem overflow', (tester) async {
    tester.view.physicalSize = const Size(1080, 1500); // short screen
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (c) => Scaffold(body: Column(children: [
      TextButton(onPressed: () => showCalendarSheet(c, DateTime.now()), child: const Text('cal')),
      TextButton(onPressed: () => showMonthPicker(c, DateTime.now(), addMonths(DateTime.now(), 24)), child: const Text('mes')),
      TextButton(onPressed: () => showAddSheet(c), child: const Text('add')),
    ])))));
    for (final t in ['cal', 'mes', 'add']) {
      await tester.tap(find.text(t));
      await tester.pump(const Duration(seconds: 1));
      expect(tester.takeException(), isNull, reason: t);
      await tester.tapAt(const Offset(20, 20));
      await tester.pump(const Duration(seconds: 1));
    }
  });

  test('meta nunca fica negativa: retirar, editar, excluir, duplicar e importar', () {
    s.addGoal('Trava', 1000, DateTime(2045, 1, 1), Icons.flag_rounded, 500);
    final g = s.goals.last;
    final today = DateTime.now();
    String? move(String cat, Kind kind, double v) =>
        s.add(title: '', categoryId: cat, subId: g.id, amount: v, kind: kind, date: today, accountId: 'cc');
    List<Txn> entries() => s.monthItemsFor(today).where((t) => t.subId == g.id).toList();

    expect(move('metas', Kind.expense, 500), isNull);
    expect(move('metas_ret', Kind.income, 1762.5), 'Você só tem R\$ 1000,00 na meta "Trava".');
    expect(entries().length, 1);
    expect(g.saved, 1000);
    expect(move('metas_ret', Kind.income, 1000), isNull); // exactly everything is fine
    expect(g.saved, 0);

    final deposit = entries().firstWhere((t) => t.categoryId == 'metas');
    final withdrawal = entries().firstWhere((t) => t.categoryId == 'metas_ret');
    expect(s.remove(deposit), contains('negativa em R\$ 500,00'));
    expect(s.update(deposit.copyWith(amount: 400)), contains('negativa em R\$ 100,00'));
    expect(s.update(withdrawal.copyWith(amount: 1000.01)), contains('negativa'));
    expect(s.duplicate(withdrawal), contains('Você só tem R\$ 0,00'));
    expect(
      s.addBatch([
        (title: 'x', categoryId: 'metas_ret', subId: g.id, amount: 1.0, kind: Kind.income, date: today, accountId: 'cc', isCard: false),
      ]),
      contains('Você só tem'),
    );
    expect(entries().length, 2);
    expect(s.byId(deposit.id)!.amount, 500);
    expect(s.update(withdrawal.copyWith(amount: 200)), isNull);
    expect(g.saved, 800);
    expect(s.remove(s.byId(withdrawal.id)!), isNull);
    expect(g.saved, 1000);
  });

  test('metas: aporte e retirada pela categoria Metas', () {
    s.addGoal('Teste', 1000, DateTime(2045, 1, 1), Icons.flag_rounded, 100);
    final g = s.goals.last;
    expect(g.saved, 100);
    expect(categoryById('metas').subs.any((x) => x.id == g.id), isTrue);
    s.add(title: '', categoryId: 'metas', subId: g.id, amount: 300, kind: Kind.expense, date: DateTime.now(), accountId: 'cc');
    expect(g.saved, 400);
    s.add(title: '', categoryId: 'metas_ret', subId: g.id, amount: 150, kind: Kind.income, date: DateTime.now(), accountId: 'cc');
    expect(g.saved, 250);
    final dep = s.monthItemsFor(DateTime.now()).firstWhere((t) => t.subId == g.id && t.categoryId == 'metas');
    expect(s.remove(dep), contains('negativa')); // would leave 100 - 150
    expect(g.saved, 250);
    expect(parseMoney('1.234,56'), 1234.56);
  });

  testWidgets('configurações: tema escuro, perfil e sair', (tester) async {
    tester.view.physicalSize = const Size(1080, 2200);
    tester.view.devicePixelRatio = 3;
    addTearDown(() {
      tester.view.reset();
      setDarkMode(false);
    });
    await tester.pumpWidget(const FinanceApp());
    await tester.pump(const Duration(seconds: 2));
    await tester.tap(find.text('Ajustes'));
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Configurações'), findsOneWidget);
    expect(find.text('Minhas contas'), findsOneWidget);
    expect(find.text('Meus cartões'), findsOneWidget);
    await tester.tap(find.text('Escuro'));
    await tester.pump(const Duration(seconds: 2));
    expect(C.dark, isTrue);
    expect(find.text('Configurações'), findsOneWidget); // stays on the same tab
    await tester.tap(find.text('Usuário'));
    await tester.pumpAndSettle(const Duration(milliseconds: 100), EnginePhase.sendSemanticsUpdate, const Duration(seconds: 3));
    expect(find.text('Editar perfil'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.arrow_back_rounded));
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Análises'));
    await tester.pump(const Duration(seconds: 2));
    await tester.tap(find.text('Metas'));
    await tester.pump(const Duration(seconds: 2));
    await tester.tap(find.byIcon(Icons.add_rounded).first);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Nova meta'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
