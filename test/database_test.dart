import 'dart:io';

import 'package:finance_app/data/app_database.dart';
import 'package:finance_app/data/repositories.dart';
import 'package:finance_app/store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Uses a real SQLite file. Closing and opening it again stands for closing and opening the app.
void main() {
  sqfliteFfiInit();
  final s = Store.i;
  late Directory dir;
  late AppDatabase database;

  Future<void> openApp() => s.start(
    open: () async => database = await AppDatabase.open(factory: databaseFactoryFfi, path: '${dir.path}/test.db'),
  );
  Future<void> reopenApp() async {
    await s.saved;
    await database.close();
    s.user = null;
    await openApp();
  }

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('infinance');
    await openApp();
  });
  tearDown(() async {
    await s.saved;
    await s.signOut();
    await database.close();
    await dir.delete(recursive: true);
  });

  void addExpense(String title, {int installments = 1}) => s.add(
    title: title,
    categoryId: 'compras',
    amount: 300,
    kind: Kind.expense,
    date: DateTime(2026, 1, 31),
    accountId: 'cc',
    installments: installments,
  );
  List<Map<String, Object?>> clean(List<Map<String, Object?>> rows) => rows.map((r) => {...r}).toList();

  test('cadastro valida os dados e não guarda a senha em texto', () async {
    expect(await s.signUp('Ana', 'invalido', '123456'), 'E-mail inválido');
    expect(await s.signUp('Ana', 'ana@x.com', '123'), contains('Senha fraca'));
    expect(await s.signUp('Ana', 'ana@x.com', '123456'), isNull);
    expect(s.accounts.single.name, 'Conta Corrente');
    expect((await database.db.query('users')).single['password_hash'], isNot(contains('123456')));
    await s.signOut();
    expect(await s.signUp('Outra', 'ANA@x.com', '123456'), contains('Já existe'));
    expect(s.user, isNull);
  });

  test('entrar, sair e trocar a senha', () async {
    await s.signUp('Ana', 'ana@x.com', '123456');
    expect(await s.changePassword('errada', 'nova123'), 'Senha atual incorreta');
    expect(await s.changePassword('123456', 'nova123'), isNull);
    await s.signOut();
    expect(await s.signIn('ana@x.com', '123456'), 'E-mail ou senha incorretos');
    expect(await s.signIn(' Ana@X.com ', 'nova123'), isNull);
    expect(s.profile.name, 'Ana');
  });

  test('tudo continua salvo depois de fechar e abrir o app', () async {
    await s.signUp('Ana', 'ana@x.com', '123456');
    addExpense('TV', installments: 3);
    s.addAccount('Banco', 50);
    s.addCard('Visa', 10, 900, brand: 'visa', last4: '4242', expiry: '12/29');
    s.addGoal('Viagem', 1000, DateTime(2027, 5, 1), Icons.flight_takeoff_rounded, 100);
    s.setFavoriteAccount(s.accounts.last.id);
    s.updateProfile(name: 'Ana Maria');
    await reopenApp();

    expect(s.user!.email, 'ana@x.com'); // still signed in
    expect(s.profile.name, 'Ana Maria');
    expect(s.accounts.map((a) => a.name), ['Conta Corrente', 'Banco']);
    expect(s.favAccount.name, 'Banco');
    expect(s.cards.single.limit, 900);
    expect([s.cards.single.brand, s.cards.single.last4, s.cards.single.expiry], ['visa', '4242', '12/29']);
    expect(s.favCardId, s.cards.single.id);
    expect(s.goals.single.due, DateTime(2027, 5, 1));
    expect(s.goals.single.icon, Icons.flight_takeoff_rounded);
    final tv = [for (var m = 1; m <= 3; m++) ...s.monthItemsFor(DateTime(2026, m))];
    expect(tv.map((t) => t.date.day), [31, 28, 31]);
    expect(tv.map((t) => t.inst), [1, 2, 3]);
  });

  test('editar, excluir e duplicar chegam ao banco', () async {
    await s.signUp('Ana', 'ana@x.com', '123456');
    addExpense('TV', installments: 3);
    addExpense('Livro');
    final tv = s.monthItemsFor(DateTime(2026, 2)).single;
    s.update(tv.copyWith(title: 'TV nova'), following: true);
    final book = s.monthItemsFor(DateTime(2026, 1)).firstWhere((t) => t.title == 'Livro');
    s.duplicate(book);
    s.remove(book);
    s.addGoal('Apagar', 10, null, Icons.flag_rounded, 0);
    s.removeGoal(s.goals.single);
    await s.saved;

    final rows = clean(await database.db.query('transactions', orderBy: 'id'));
    expect(rows.map((r) => r['title']), ['TV', 'TV nova', 'TV nova', 'Livro']);
    expect(await database.db.query('goals'), isEmpty);
  });

  test('banco da versão 1 é atualizado sem perder os cartões', () async {
    final path = '${dir.path}/old.db';
    final old = await databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, _) => db.execute(
          'CREATE TABLE cards (user_id INTEGER, id TEXT, name TEXT, closing_day INTEGER, credit_limit REAL)',
        ),
      ),
    );
    await old.insert('cards', {'user_id': 1, 'id': 'c1', 'name': 'Antigo', 'closing_day': 5, 'credit_limit': 100.0});
    await old.close();
    final now = await AppDatabase.open(factory: databaseFactoryFfi, path: path);
    final card = (await const CardRepository().findAll(now.db, 1)).single;
    expect([card.name, card.limit, card.last4], ['Antigo', 100, '']);
    await now.close();
  });

  test('um usuário não vê os dados do outro', () async {
    await s.signUp('Ana', 'ana@x.com', '123456', demo: true);
    final demoCount = (await database.db.query('transactions')).length;
    expect(demoCount, greaterThan(5));
    await s.signOut();
    await s.signUp('Bia', 'bia@x.com', '123456');
    expect(await s.hasNoData, isTrue);
    await s.signOut();
    await s.signIn('ana@x.com', '123456');
    expect(s.goals.length, 4);
    expect((await database.db.query('transactions')).length, demoCount);
  });

  test('importação grande é salva por inteiro', () async {
    await s.signUp('Ana', 'ana@x.com', '123456');
    s.addBatch([
      for (var i = 0; i < 1200; i++)
        (title: 'Item $i', categoryId: 'compras', subId: null, amount: 1.0, kind: Kind.expense,
         date: DateTime(2026, 1, 1 + i % 28), accountId: 'cc', isCard: false),
    ]);
    await s.saved;
    expect((await database.db.query('transactions')).length, 1200);
  });
}

extension on Store {
  Future<bool> get hasNoData async =>
      goals.isEmpty && cards.isEmpty && accounts.length == 1 && monthItemsFor(DateTime.now()).isEmpty;
}
