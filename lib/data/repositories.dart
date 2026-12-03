import 'package:sqflite/sqflite.dart';

import '../store.dart';

typedef Row = Map<String, Object?>;

/// Reads and writes one table. Each subclass only says how its object becomes a row and back.
///
/// Methods receive a [DatabaseExecutor] so they work both alone and inside a transaction.
abstract class Repository<T> {
  const Repository();

  String get table;

  /// Creation order by default.
  String get orderBy => 'rowid';

  Row toRow(T item);
  T fromRow(Row r);

  Future<List<T>> findAll(DatabaseExecutor db, int userId) async {
    final rows = await db.query(table, where: 'user_id = ?', whereArgs: [userId], orderBy: orderBy);
    return rows.map(fromRow).toList();
  }

  /// Inserts each item, or replaces the one with the same id.
  Future<void> saveAll(DatabaseExecutor db, int userId, Iterable<T> items) async {
    final batch = db.batch();
    for (final item in items) {
      batch.insert(table, {'user_id': userId, ...toRow(item)}, conflictAlgorithm: ConflictAlgorithm.replace);
    }
    await batch.commit(noResult: true);
  }

  Future<void> deleteAll(DatabaseExecutor db, int userId, Iterable<Object> ids) async {
    final batch = db.batch();
    for (final id in ids) {
      batch.delete(table, where: 'user_id = ? AND id = ?', whereArgs: [userId, id]);
    }
    await batch.commit(noResult: true);
  }
}

class AccountRepository extends Repository<Account> {
  const AccountRepository();

  @override
  String get table => 'accounts';

  @override
  Row toRow(Account a) => {'id': a.id, 'name': a.name, 'initial': a.initial};

  @override
  Account fromRow(Row r) => Account(r['id'] as String, r['name'] as String, (r['initial'] as num).toDouble());
}

class CardRepository extends Repository<CardAcct> {
  const CardRepository();

  @override
  String get table => 'cards';

  @override
  Row toRow(CardAcct c) => {
    'id': c.id,
    'name': c.name,
    'closing_day': c.closingDay,
    'credit_limit': c.limit,
    'brand': c.brand,
    'last4': c.last4,
    'expiry': c.expiry,
  };

  @override
  CardAcct fromRow(Row r) => CardAcct(
    r['id'] as String,
    r['name'] as String,
    r['closing_day'] as int,
    (r['credit_limit'] as num).toDouble(),
    brand: r['brand'] as String,
    last4: r['last4'] as String,
    expiry: r['expiry'] as String,
  );
}

class GoalRepository extends Repository<Goal> {
  const GoalRepository();

  @override
  String get table => 'goals';

  /// Icons can't be stored, so a goal keeps the position of its icon in [goalIcons].
  @override
  Row toRow(Goal g) => {
    'id': g.id,
    'name': g.name,
    'target': g.target,
    'base': g.base,
    'icon': goalIcons.indexOf(g.icon).clamp(0, goalIcons.length - 1),
    'due': g.due?.toIso8601String(),
    'label': g.label,
  };

  @override
  Goal fromRow(Row r) => Goal(
    r['id'] as String,
    r['name'] as String,
    (r['target'] as num).toDouble(),
    (r['base'] as num).toDouble(),
    goalIcons[(r['icon'] as int).clamp(0, goalIcons.length - 1)],
    due: r['due'] == null ? null : DateTime.parse(r['due'] as String),
    label: r['label'] as String?,
  );
}

class TxnRepository extends Repository<Txn> {
  const TxnRepository();

  @override
  String get table => 'transactions';

  // Replacing a row changes its rowid, so sort by id to keep the order after an edit.
  @override
  String get orderBy => 'id';

  /// SQLite has no true/false: 1 = true, 0 = false.
  @override
  Row toRow(Txn t) => {
    'id': t.id,
    'title': t.title,
    'category_id': t.categoryId,
    'sub_id': t.subId,
    'amount': t.amount,
    'kind': t.kind.name,
    'date': t.date.toIso8601String(),
    'account_id': t.accountId,
    'is_card': t.isCard ? 1 : 0,
    'inst': t.inst,
    'inst_total': t.instTotal,
    'recurring': t.recurring ? 1 : 0,
    'series': t.group,
  };

  @override
  Txn fromRow(Row r) => Txn(
    r['id'] as int,
    r['title'] as String,
    r['category_id'] as String,
    (r['amount'] as num).toDouble(),
    Kind.values.byName(r['kind'] as String),
    DateTime.parse(r['date'] as String),
    accountId: r['account_id'] as String,
    isCard: r['is_card'] == 1,
    inst: r['inst'] as int,
    instTotal: r['inst_total'] as int,
    subId: r['sub_id'] as String?,
    recurring: r['recurring'] == 1,
    group: r['series'] as int?,
  );
}
