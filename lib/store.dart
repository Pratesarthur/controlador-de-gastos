import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:sqflite/sqflite.dart' show DatabaseExecutor;

import 'card_brand.dart';
import 'categories.dart';
import 'data/app_database.dart';
import 'data/auth_service.dart';
import 'data/repositories.dart';
import 'theme.dart';

export 'categories.dart';

/// App state. Screens listen to it with ListenableBuilder.
///
/// The lists below are an in-memory copy of the signed-in user's rows in the SQLite database:
/// every change is applied here first (so the UI updates instantly) and then saved there.

/// A bank account (money available).
class Account {
  final String id, name;
  final double initial;
  Account(this.id, this.name, this.initial);
}

/// A credit card. The cycle starts the day after [closingDay] and ends on [closingDay].
class CardAcct {
  final String id, name;
  final int closingDay; // 1..28
  final double limit;
  final String brand, last4, expiry; // empty on cards made before these fields existed
  CardAcct(this.id, this.name, this.closingDay, this.limit, {this.brand = '', this.last4 = '', this.expiry = ''});
  CardBrand get cardBrand => CardBrand.byName(brand);
}

class Cycle {
  final DateTime start, end;
  final double spent;
  final int daysLeft;
  const Cycle(this.start, this.end, this.spent, this.daysLeft);
}

class Txn {
  final int id;
  final String title, categoryId;
  final String? subId;
  final double amount; // always positive
  final Kind kind;
  final DateTime date;
  final String accountId; // account id, or card id when [isCard]
  final bool isCard;
  final int inst,
      instTotal; // installment / occurrence number and total (1/1 = single)
  final bool recurring; // monthly recurrence (instTotal = number of months)
  final int?
  group; // shared by every entry created together (installments / recurrence)
  const Txn(
    this.id,
    this.title,
    this.categoryId,
    this.amount,
    this.kind,
    this.date, {
    this.accountId = 'cc',
    this.isCard = false,
    this.inst = 1,
    this.instTotal = 1,
    this.subId,
    this.recurring = false,
    this.group,
  });
  Category get category => categoryById(categoryId);
  Sub? get sub => category.subById(subId);
  bool get isInstallment => instTotal > 1 && !recurring;
  bool get isSeries => instTotal > 1;

  Txn copyWith({
    String? title,
    String? categoryId,
    Object? subId = _keep,
    double? amount,
    Kind? kind,
    DateTime? date,
    String? accountId,
    bool? isCard,
  }) => Txn(
    id,
    title ?? this.title,
    categoryId ?? this.categoryId,
    amount ?? this.amount,
    kind ?? this.kind,
    date ?? this.date,
    accountId: accountId ?? this.accountId,
    isCard: isCard ?? this.isCard,
    inst: inst,
    instTotal: instTotal,
    subId: identical(subId, _keep) ? this.subId : subId as String?,
    recurring: recurring,
    group: group,
  );
}

const Object _keep = Object();

/// One purchase split into installments, summarised.
class Plan {
  final String title, categoryId, source;
  final bool isCard;
  final int count, paidCount;
  final double total, paid, perInstallment;
  final DateTime first, last;
  const Plan(
    this.title,
    this.categoryId,
    this.source,
    this.isCard,
    this.count,
    this.paidCount,
    this.total,
    this.paid,
    this.perInstallment,
    this.first,
    this.last,
  );
  bool get active => paidCount < count;
  double get remaining => total - paid;
  Category get category => categoryById(categoryId);
}

class Goal {
  final String id, name;
  final String? label; // fixed text shown instead of the deadline (demo goals)
  final double target, base; // base = amount already saved when the goal was created
  final DateTime? due;
  final IconData icon;
  double saved; // base + deposits - withdrawals (kept in sync by the Store)
  Goal(this.id, this.name, this.target, this.base, this.icon, {this.due, this.label}) : saved = base;
  String get deadline => label ?? (due == null ? 'sem prazo' : 'até ${monthShort[due!.month - 1]} ${due!.year}');
  double get progress => target <= 0 ? 0 : (saved / target).clamp(0.0, 1.0);
  bool get done => saved >= target;
}

/// Icons a goal can use (stored in the database by position, so only append to this list).
const goalIcons = <IconData>[
  Icons.flag_rounded,
  Icons.shield_outlined,
  Icons.flight_takeoff_rounded,
  Icons.home_outlined,
  Icons.directions_car_outlined,
  Icons.laptop_mac_rounded,
  Icons.school_outlined,
  Icons.favorite_border_rounded,
  Icons.celebration_outlined,
  Icons.savings_outlined,
];

/// The signed-in user's profile (saved in the users table).
class Profile {
  String name = 'Usuário';
  String email = '';
  Uint8List? photo;
}

const monthNames = [
  'Janeiro',
  'Fevereiro',
  'Março',
  'Abril',
  'Maio',
  'Junho',
  'Julho',
  'Agosto',
  'Setembro',
  'Outubro',
  'Novembro',
  'Dezembro',
];
const monthShort = [
  'jan',
  'fev',
  'mar',
  'abr',
  'mai',
  'jun',
  'jul',
  'ago',
  'set',
  'out',
  'nov',
  'dez',
];

String dayLabel(DateTime d) {
  final n = DateTime.now();
  final diff = DateTime(
    n.year,
    n.month,
    n.day,
  ).difference(DateTime(d.year, d.month, d.day)).inDays;
  if (diff == 0) return 'Hoje';
  if (diff == 1) return 'Ontem';
  return '${d.day} ${monthShort[d.month - 1]}';
}

String shortDate(DateTime d) => '${d.day} ${monthShort[d.month - 1]}';

DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

/// Same day [k] months later, clamped to the month length (31 jan + 1 → 28/29 fev).
DateTime addMonths(DateTime d, int k) {
  final m = DateTime(d.year, d.month + k, 1);
  final last = DateTime(m.year, m.month + 1, 0).day;
  return DateTime(m.year, m.month, min(d.day, last));
}

class Store extends ChangeNotifier {
  Store._() {
    goalSubsProvider = () => [for (final g in goals) Sub(g.id, g.name)];
  }
  static final Store i = Store._();

  /// Example data for a new account (sign-up option), so the charts have something to show.
  void _seedDemo() {
    final n = DateTime.now();
    DateTime day(int back) =>
        DateTime(n.year, n.month, n.day).subtract(Duration(days: back));
    final closing =
        (n.day + 7) % 28 + 1; // keeps the demo cycle containing recent days
    accounts.addAll([
      Account('cc', 'Conta Corrente', 3000),
      Account('poup', 'Poupança', 5200),
    ]);
    cards.addAll([
      CardAcct('card1', 'Cartão Platinum', closing, 8000, brand: 'mastercard', last4: '4821', expiry: '08/29'),
      CardAcct('card2', 'Cartão Virtual', 20, 2500, brand: 'visa', last4: '1907', expiry: '03/30'),
    ]);
    favAccountId = 'cc';
    favCardId = 'card1';
    goals.addAll([
      Goal('g1', 'Reserva de emergência', 12000, 7800, Icons.shield_outlined, label: 'até dez 2027'),
      Goal('g2', 'Viagem de férias', 5000, 2150, Icons.flight_takeoff_rounded, label: 'até jul 2027'),
      Goal('g3', 'Notebook novo', 4500, 4500, Icons.laptop_mac_rounded, label: 'concluída'),
      Goal('g4', 'Entrada do apartamento', 60000, 9400, Icons.home_outlined, label: 'até 2030'),
    ]);
    _items.addAll([
      Txn(
        1,
        'Salário',
        'salario',
        6500,
        Kind.income,
        DateTime(n.year, n.month, 1),
      ),
      Txn(
        2,
        'Aluguel',
        'moradia',
        1850,
        Kind.expense,
        DateTime(n.year, n.month, 1),
      ),
      Txn(
        3,
        'Supermercado',
        'alimentacao',
        412.35,
        Kind.expense,
        day(1),
        subId: 'mercado',
      ),
      Txn(
        4,
        'Uber',
        'transporte',
        38.90,
        Kind.expense,
        day(0),
        accountId: 'card1',
        isCard: true,
      ),
      Txn(
        5,
        'Jantar com amigos',
        'alimentacao',
        126.50,
        Kind.expense,
        day(2),
        subId: 'restaurantes',
        accountId: 'card1',
        isCard: true,
      ),
      Txn(
        6,
        'Cinema',
        'lazer',
        64,
        Kind.expense,
        day(3),
        accountId: 'card1',
        isCard: true,
      ),
      Txn(7, 'Farmácia', 'saude', 89.9, Kind.expense, day(4)),
      Txn(8, 'Projeto freelance', 'freela', 800, Kind.income, day(5)),
      Txn(
        9,
        'Feira',
        'alimentacao',
        96.75,
        Kind.expense,
        day(6),
        subId: 'mercado',
      ),
      Txn(
        10,
        'Combustível',
        'transporte',
        210,
        Kind.expense,
        day(7),
        accountId: 'card1',
        isCard: true,
      ),
    ]);
    _items.removeWhere(
      (t) => t.date.isAfter(n),
    ); // early in the month: drop future-dated seeds
    // history for the previous 5 months (feeds Análises)
    const extra = [350.0, 120.0, 540.0, 80.0, 260.0];
    const food = [980.0, 1120.0, 870.0, 1040.0, 930.0];
    for (var k = 1; k <= 5; k++) {
      final id = 100 + k * 10;
      _items.addAll([
        Txn(
          id,
          'Salário',
          'salario',
          6500,
          Kind.income,
          DateTime(n.year, n.month - k, 1),
        ),
        if (k.isEven)
          Txn(
            id + 1,
            'Projeto freelance',
            'freela',
            900.0 + k * 60,
            Kind.income,
            DateTime(n.year, n.month - k, 12),
          ),
        Txn(
          id + 2,
          'Aluguel',
          'moradia',
          1850,
          Kind.expense,
          DateTime(n.year, n.month - k, 1),
        ),
        Txn(
          id + 3,
          'Mercado',
          'alimentacao',
          food[k - 1],
          Kind.expense,
          DateTime(n.year, n.month - k, 9),
          subId: 'mercado',
        ),
        Txn(
          id + 4,
          'Lazer e restaurantes',
          'lazer',
          extra[k - 1] + 400,
          Kind.expense,
          DateTime(n.year, n.month - k, 18),
          accountId: 'card1',
          isCard: true,
        ),
        Txn(
          id + 5,
          'Transporte',
          'transporte',
          300.0 + k * 25,
          Kind.expense,
          DateTime(n.year, n.month - k, 22),
          accountId: 'card1',
          isCard: true,
        ),
      ]);
    }
    // demo installments + a recurring subscription (feeds Análises ▸ Parcelas)
    final base = DateTime(n.year, n.month, 5);
    _create(
      title: 'Notebook',
      categoryId: 'compras',
      subId: 'eletronicos',
      amount: 4200,
      kind: Kind.expense,
      date: addMonths(base, -3),
      accountId: 'card1',
      isCard: true,
      count: 10,
    );
    _create(
      title: 'Geladeira',
      categoryId: 'compras',
      subId: 'casa',
      amount: 3000,
      kind: Kind.expense,
      date: addMonths(base, -1),
      accountId: 'card1',
      isCard: true,
      count: 6,
    );
    _create(
      title: 'Curso de inglês',
      categoryId: 'educacao',
      subId: 'cursos',
      amount: 2400,
      kind: Kind.expense,
      date: base,
      accountId: 'card2',
      isCard: true,
      count: 12,
    );
    _create(
      title: 'Streaming',
      categoryId: 'assinaturas',
      subId: 'streaming',
      amount: 39.9,
      kind: Kind.expense,
      date: addMonths(base, -2),
      accountId: 'card2',
      isCard: true,
      count: 24,
      recurring: true,
    );
  }
  final List<Txn> _items = [];
  final List<Account> accounts = [];
  final List<CardAcct> cards = [];
  final List<Goal> goals = [];
  String favAccountId = '', favCardId = '';
  int _nextId = 0;
  DateTime month = DateTime(DateTime.now().year, DateTime.now().month);
  double budget = 4000;

  final Profile profile = Profile();

  // ------------------------------------------------------------ session and database

  static const _accountRepo = AccountRepository();
  static const _cardRepo = CardRepository();
  static const _goalRepo = GoalRepository();
  static const _txnRepo = TxnRepository();

  // Null until start(), and always null in the tests that use startOffline().
  AppDatabase? _database;
  AuthService? _auth;

  /// Demo data, no login, nothing saved. Used by the automated tests of the screens.
  bool offline = false;

  @visibleForTesting
  void startOffline() {
    if (offline) return;
    offline = authKnown = true;
    _seedDemo();
    notifyListeners();
  }

  /// The signed-in user (null = show the login screen).
  AppUser? user;

  /// False until the database tells us whether someone is already signed in.
  bool authKnown = false;

  /// True while the user's data is being read.
  bool loading = false;

  /// Set when the database could not be opened or read.
  String? loadError;

  /// Unique id: never repeats.
  int _newId() => _nextId = max(_nextId + 1, DateTime.now().microsecondsSinceEpoch);

  /// Saves several changes at once (all succeed or none do). The UI doesn't wait; if saving
  /// fails, the lists are read again so the screen never shows something that was not saved.
  /// Returns whether it was saved.
  Future<bool> _commit(Future<void> Function(DatabaseExecutor db, int userId) write) async {
    final database = _database, u = user;
    if (database == null || u == null) return offline;
    final task = database.db.transaction((tx) => write(tx, u.id));
    _lastWrite = task.then((_) {}, onError: (_) {});
    try {
      await task;
      return true;
    } catch (e) {
      debugPrint('SQLite write failed: $e');
      if (user?.id == u.id) await _load(u);
      return false;
    }
  }

  Future<void> _lastWrite = Future.value();

  /// Completes when the changes made so far are in the database.
  @visibleForTesting
  Future<void> get saved => _lastWrite;

  /// Called once from main(): opens the database and continues the last session.
  Future<void> start({Future<AppDatabase> Function() open = AppDatabase.open}) async {
    try {
      final database = _database = await open();
      final auth = _auth = AuthService(database.db);
      final u = await auth.currentUser();
      authKnown = true;
      if (u == null) return notifyListeners();
      await _load(u);
    } catch (e) {
      authKnown = true;
      _onLoadError(e);
    }
  }

  /// Reads everything the user has. The login screen goes away when this is done.
  Future<void> _load(AppUser u) async {
    _clearLocal();
    user = u;
    loading = true;
    loadError = null;
    notifyListeners();
    try {
      final db = _database!.db;
      final rows = await db.query('users', where: 'id = ?', whereArgs: [u.id]);
      final fresh = AppUser.fromRow(rows.single);
      final loadedAccounts = await _accountRepo.findAll(db, u.id);
      final loadedCards = await _cardRepo.findAll(db, u.id);
      final loadedGoals = await _goalRepo.findAll(db, u.id);
      final loadedTxns = await _txnRepo.findAll(db, u.id);
      if (user?.id != u.id) return; // signed out meanwhile
      _clearLocal();
      user = fresh;
      profile
        ..name = fresh.name
        ..email = fresh.email
        ..photo = fresh.photo;
      favAccountId = fresh.favAccountId;
      favCardId = fresh.favCardId;
      accounts.addAll(loadedAccounts);
      cards.addAll(loadedCards);
      goals.addAll(loadedGoals);
      _items.addAll(loadedTxns);
      loading = false;
      notifyListeners();
    } catch (e) {
      _onLoadError(e);
    }
  }

  void _onLoadError(Object e) {
    debugPrint('SQLite failed: $e');
    loadError = 'Não foi possível carregar seus dados.\n$e';
    loading = false;
    notifyListeners();
  }

  void _clearLocal() {
    _items.clear();
    accounts.clear();
    cards.clear();
    goals.clear();
    favAccountId = favCardId = '';
    profile
      ..name = 'Usuário'
      ..email = ''
      ..photo = null;
    month = DateTime(DateTime.now().year, DateTime.now().month);
  }

  /// First data of a new account: a starter account or, if asked, the demo data.
  Future<void> _createStarterData(DatabaseExecutor db, int userId, bool demo) async {
    if (demo) {
      _seedDemo();
    } else {
      accounts.add(Account('cc', 'Conta Corrente', 0));
      favAccountId = 'cc';
    }
    await _accountRepo.saveAll(db, userId, accounts);
    await _cardRepo.saveAll(db, userId, cards);
    await _goalRepo.saveAll(db, userId, goals);
    await _txnRepo.saveAll(db, userId, _items);
    await _updateUser(db, userId, {'fav_account_id': favAccountId, 'fav_card_id': favCardId});
  }

  Future<void> _updateUser(DatabaseExecutor db, int userId, Map<String, Object?> changes) =>
      db.update('users', changes, where: 'id = ?', whereArgs: [userId]);

  /// Returns an error message in Portuguese, or null on success.
  Future<String?> signIn(String email, String pass) =>
      _authCall((auth) async => _load(await auth.signIn(email, pass)));

  /// Creates the account with its first data, all or nothing, and signs in.
  Future<String?> signUp(String name, String email, String pass, {bool demo = false}) => _authCall((auth) async {
    _clearLocal();
    final u = await auth.signUp(name, email, pass, setup: (tx, id) => _createStarterData(tx, id, demo));
    await _load(u);
  });

  Future<void> signOut() async {
    await _auth?.signOut();
    _clearLocal();
    user = null;
    loading = false;
    loadError = null;
    notifyListeners();
  }

  /// The current password is asked again before changing it.
  Future<String?> changePassword(String current, String next) async {
    final u = user;
    if (u == null) return 'Você não está conectado';
    return _authCall((auth) => auth.changePassword(u.id, current, next));
  }

  Future<String?> _authCall(Future<void> Function(AuthService auth) f) async {
    final auth = _auth;
    if (auth == null) return 'O banco de dados não está disponível';
    try {
      await f(auth);
      return null;
    } on AuthException catch (e) {
      return e.message;
    } catch (e) {
      debugPrint('Auth failed: $e');
      return 'Algo deu errado. Tente de novo';
    }
  }

  @override
  void notifyListeners() {
    _syncGoals();
    super.notifyListeners();
  }

  void _syncGoals() {
    for (final g in goals) {
      g.saved = max(0, _goalBalance(g, _items));
    }
  }

  /// Base + deposits - withdrawals among [items]. Below zero = more was taken out than put in.
  static double _goalBalance(Goal g, Iterable<Txn> items) {
    var cents = (g.base * 100).round();
    for (final t in items) {
      if (t.subId != g.id) continue;
      if (t.categoryId == 'metas') cents += (t.amount * 100).round();
      if (t.categoryId == 'metas_ret') cents -= (t.amount * 100).round();
    }
    return cents / 100;
  }

  /// Undoes the change made since [before] if it took a goal below zero, and says why.
  /// A goal that was already negative may still be improved, just not made worse.
  String? _undoIfGoalNegative(List<Txn> before, {bool adding = false}) {
    for (final g in goals) {
      final was = _goalBalance(g, before), now = _goalBalance(g, _items);
      if (now >= 0 || now >= was) continue;
      _items
        ..clear()
        ..addAll(before);
      return adding
          ? 'Você só tem ${_reais(max(0, was))} na meta "${g.name}".'
          : 'Isso deixaria a meta "${g.name}" negativa em ${_reais(-now)}.';
    }
    return null;
  }

  static String _reais(double v) => 'R\$ ${v.toStringAsFixed(2).replaceAll('.', ',')}';

  void addGoal(String name, double target, DateTime? due, IconData icon, double initial) {
    final id = _newId();
    final g = Goal('g$id', name, target, initial, icon, due: due);
    goals.add(g);
    _commit((db, uid) => _goalRepo.saveAll(db, uid, [g]));
    notifyListeners();
  }

  void removeGoal(Goal g) {
    goals.removeWhere((e) => e.id == g.id);
    _commit((db, uid) => _goalRepo.deleteAll(db, uid, [g.id]));
    notifyListeners();
  }

  /// The e-mail is the login, so it is not edited here.
  Future<bool> updateProfile({String? name, Object? photo = _keep}) {
    final changes = <String, Object?>{};
    if (name != null) changes['name'] = profile.name = name;
    if (!identical(photo, _keep)) {
      profile.photo = photo as Uint8List?;
      changes['photo'] = profile.photo;
    }
    final done = _commit((db, uid) => _updateUser(db, uid, changes));
    notifyListeners();
    return done;
  }


  // ------------------------------------------------------------ accounts & cards

  Account get favAccount => accounts.firstWhere(
    (a) => a.id == favAccountId,
    orElse: () => accounts.first,
  );
  CardAcct? get favCard {
    if (cards.isEmpty) return null;
    return cards.firstWhere(
      (c) => c.id == favCardId,
      orElse: () => cards.first,
    );
  }

  String sourceName(Txn t) {
    final l = t.isCard
        ? cards.where((c) => c.id == t.accountId)
        : accounts.where((a) => a.id == t.accountId);
    if (l.isEmpty) return t.isCard ? 'Cartão' : 'Conta';
    return l.first is CardAcct
        ? (l.first as CardAcct).name
        : (l.first as Account).name;
  }

  /// initial balance + incomes − expenses already happened (future installments don't count yet)
  double accountBalance(Account a) {
    final now = DateTime.now();
    var v = a.initial;
    for (final t in _items) {
      if (t.isCard || t.accountId != a.id || t.date.isAfter(now)) continue;
      v += t.kind == Kind.income ? t.amount : -t.amount;
    }
    return v;
  }

  double get totalAvailable =>
      accounts.fold(0.0, (s, a) => s + accountBalance(a));

  Cycle cycleOf(CardAcct c) {
    final today = _day(DateTime.now());
    final end = today.day <= c.closingDay
        ? DateTime(today.year, today.month, c.closingDay)
        : DateTime(today.year, today.month + 1, c.closingDay);
    final start = DateTime(end.year, end.month - 1, c.closingDay + 1);
    final spent = _items
        .where(
          (t) =>
              t.isCard &&
              t.accountId == c.id &&
              t.kind == Kind.expense &&
              !t.date.isBefore(start) &&
              !t.date.isAfter(end),
        )
        .fold(0.0, (s, t) => s + t.amount);
    return Cycle(start, end, spent, end.difference(today).inDays);
  }

  void setFavoriteAccount(String id) {
    favAccountId = id;
    _commit((db, uid) => _updateUser(db, uid, {'fav_account_id': id}));
    notifyListeners();
  }

  void setFavoriteCard(String id) {
    favCardId = id;
    _commit((db, uid) => _updateUser(db, uid, {'fav_card_id': id}));
    notifyListeners();
  }

  Future<bool> addAccount(String name, double initial) {
    final id = _newId();
    final a = Account('a$id', name, initial);
    accounts.add(a);
    final first = accounts.length == 1;
    if (first) favAccountId = a.id;
    final done = _commit((db, uid) async {
      await _accountRepo.saveAll(db, uid, [a]);
      if (first) await _updateUser(db, uid, {'fav_account_id': a.id});
    });
    notifyListeners();
    return done;
  }

  Future<bool> addCard(
    String name,
    int closingDay,
    double limit, {
    String brand = '',
    String last4 = '',
    String expiry = '',
  }) {
    final id = _newId();
    final c = CardAcct('c$id', name, closingDay.clamp(1, 28), limit, brand: brand, last4: last4, expiry: expiry);
    cards.add(c);
    final first = cards.length == 1;
    if (first) favCardId = c.id;
    final done = _commit((db, uid) async {
      await _cardRepo.saveAll(db, uid, [c]);
      if (first) await _updateUser(db, uid, {'fav_card_id': c.id});
    });
    notifyListeners();
    return done;
  }

  // ------------------------------------------------------------ months

  bool get isCurrentMonth =>
      month.year == DateTime.now().year && month.month == DateTime.now().month;

  /// Last month that has data: the current one, or later when installments extend into the future.
  DateTime get lastMonth {
    final now = DateTime.now();
    var last = DateTime(now.year, now.month);
    for (final t in _items) {
      final m = DateTime(t.date.year, t.date.month);
      if (m.isAfter(last)) last = m;
    }
    return last;
  }

  bool get canGoNext => month.isBefore(lastMonth);

  /// Jumps straight to [m] (clamped to the last month that has data).
  void setMonth(DateTime m) {
    var t = DateTime(m.year, m.month);
    if (t.isAfter(lastMonth)) t = lastMonth;
    month = t;
    notifyListeners();
  }

  void shiftMonth(int delta) {
    final m = DateTime(month.year, month.month + delta);
    if (m.isAfter(lastMonth)) return;
    month = m;
    notifyListeners();
  }

  List<Txn> get monthItems => monthItemsFor(month);

  List<Txn> monthItemsFor(DateTime m) =>
      _items
          .where((t) => t.date.year == m.year && t.date.month == m.month)
          .toList()
        ..sort(
          (a, b) => b.date != a.date
              ? b.date.compareTo(a.date)
              : b.id.compareTo(a.id),
        );

  double get income => monthItems
      .where((t) => t.kind == Kind.income)
      .fold(0.0, (s, t) => s + t.amount);
  double get expense => monthItems
      .where((t) => t.kind == Kind.expense)
      .fold(0.0, (s, t) => s + t.amount);
  double get balance => income - expense;

  /// total per category for [kind] in the selected month, largest first
  List<(Category, double)> get byCategory => catTotals(month, Kind.expense);

  /// total per category for [kind] in month [m], largest first
  List<(Category, double)> catTotals(DateTime m, Kind kind) {
    final r = <String, double>{};
    for (final t in monthItemsFor(m).where((t) => t.kind == kind)) {
      r[t.categoryId] = (r[t.categoryId] ?? 0) + t.amount;
    }
    return r.entries.map((e) => (categoryById(e.key), e.value)).toList()
      ..sort((a, b) => b.$2.compareTo(a.$2));
  }

  /// total per (category, subcategory) for [kind] in month [m], largest first
  List<(Category, Sub?, double)> subTotals(DateTime m, Kind kind) {
    final r = <String, double>{};
    for (final t in monthItemsFor(m).where((t) => t.kind == kind)) {
      final k = '${t.categoryId}|${t.subId ?? ''}';
      r[k] = (r[k] ?? 0) + t.amount;
    }
    return r.entries.map((e) {
      final p = e.key.split('|');
      final c = categoryById(p[0]);
      return (c, c.subById(p[1].isEmpty ? null : p[1]), e.value);
    }).toList()..sort((a, b) => b.$3.compareTo(a.$3));
  }

  /// Per-category totals for the last [n] months (ending at the current month), oldest first.
  List<(DateTime, Map<String, double>)> monthlyByCategory(int n, Kind kind) {
    final now = DateTime.now();
    return [
      for (var k = n - 1; k >= 0; k--)
        () {
          final m = DateTime(now.year, now.month - k);
          final r = <String, double>{};
          for (final t in monthItemsFor(m).where((t) => t.kind == kind)) {
            r[t.categoryId] = (r[t.categoryId] ?? 0) + t.amount;
          }
          return (m, r);
        }(),
    ];
  }

  /// (paid from accounts, paid with cards) for the selected month
  (double, double) get accountVsCard {
    var a = 0.0, c = 0.0;
    for (final t in monthItems.where((t) => t.kind == Kind.expense)) {
      t.isCard ? c += t.amount : a += t.amount;
    }
    return (a, c);
  }

  /// expense per account/card in the selected month, largest first
  List<(String, bool, double)> get bySource {
    final m = <String, (String, bool, double)>{};
    for (final t in monthItems.where((t) => t.kind == Kind.expense)) {
      final key = '${t.isCard}-${t.accountId}';
      final cur = m[key];
      m[key] = (sourceName(t), t.isCard, (cur?.$3 ?? 0) + t.amount);
    }
    return m.values.toList()..sort((a, b) => b.$3.compareTo(a.$3));
  }

  List<Txn> topExpenses(int n) =>
      (monthItems.where((t) => t.kind == Kind.expense).toList()
            ..sort((a, b) => b.amount.compareTo(a.amount)))
          .take(n)
          .toList();

  /// Every installment purchase (not recurring), summarised.
  List<Plan> get plans {
    final now = DateTime.now();
    final g = <int, List<Txn>>{};
    for (final t in _items.where(
      (t) => t.isInstallment && t.kind == Kind.expense && t.group != null,
    )) {
      g.putIfAbsent(t.group!, () => []).add(t);
    }
    return g.values.map((l) {
      l.sort((a, b) => a.date.compareTo(b.date));
      final total = l.fold(0.0, (a, t) => a + t.amount);
      final paidL = l.where((t) => !t.date.isAfter(now));
      final paid = paidL.fold(0.0, (a, t) => a + t.amount);
      return Plan(
        l.first.title,
        l.first.categoryId,
        sourceName(l.first),
        l.first.isCard,
        l.length,
        paidL.length,
        total,
        paid,
        l.first.amount,
        l.first.date,
        l.last.date,
      );
    }).toList()..sort((a, b) => a.last.compareTo(b.last));
  }

  /// Sum of installments per month, from the current month up to the last pending one.
  List<(DateTime, double)> installmentHorizon() {
    final now = DateTime.now();
    final start = DateTime(now.year, now.month);
    final active = <int>{
      for (final p in _items.where(
        (t) => t.isInstallment && t.group != null && t.date.isAfter(now),
      ))
        p.group!,
    };
    final sums = <DateTime, double>{};
    for (final t in _items.where(
      (t) =>
          t.isInstallment && t.kind == Kind.expense && active.contains(t.group),
    )) {
      final m = DateTime(t.date.year, t.date.month);
      if (m.isBefore(start)) continue;
      sums[m] = (sums[m] ?? 0) + t.amount;
    }
    if (sums.isEmpty) return [];
    final last = sums.keys.reduce((a, b) => a.isAfter(b) ? a : b);
    final out = <(DateTime, double)>[];
    for (var m = start; !m.isAfter(last); m = DateTime(m.year, m.month + 1)) {
      out.add((m, sums[m] ?? 0));
    }
    return out;
  }

  /// installments still to be charged after today
  double get futureInstallments => _items
      .where(
        (t) =>
            t.isInstallment &&
            t.kind == Kind.expense &&
            t.date.isAfter(DateTime.now()),
      )
      .fold(0.0, (s, t) => s + t.amount);

  /// Income/expense totals for the last [n] months, oldest first (ending at the current month).
  List<(DateTime, double, double)> monthlyTotals(int n) {
    final now = DateTime.now();
    return [
      for (var k = n - 1; k >= 0; k--)
        () {
          final m = DateTime(now.year, now.month - k);
          final l = _items.where(
            (t) => t.date.year == m.year && t.date.month == m.month,
          );
          double sum(Kind kd) =>
              l.where((t) => t.kind == kd).fold(0.0, (s, t) => s + t.amount);
          return (m, sum(Kind.income), sum(Kind.expense));
        }(),
    ];
  }

  /// Deposits [v] into goal [g] from the favourite account (recorded as a transaction).
  void contribute(Goal g, double v) => add(
        title: 'Aporte: ${g.name}',
        categoryId: 'metas',
        subId: g.id,
        amount: v,
        kind: Kind.expense,
        date: DateTime.now(),
        accountId: favAccountId,
      );

  // ------------------------------------------------------------ adding / editing

  /// Creates the entries without notifying or saving, and returns them. For [count] > 1 one entry
  /// is created per month. Installments: when [amountIsTotal] the total is split (the last one
  /// absorbs the rounding), otherwise [amount] is the value of each one. Recurring entries always
  /// repeat [amount].
  List<Txn> _create({
    required String title,
    required String categoryId,
    String? subId,
    required double amount,
    required Kind kind,
    required DateTime date,
    required String accountId,
    bool isCard = false,
    int count = 1,
    bool amountIsTotal = true,
    bool recurring = false,
  }) {
    final cat = categoryById(categoryId);
    final name = title.isEmpty ? (cat.subById(subId)?.name ?? cat.name) : title;
    final n = max(1, min(count, maxInstallments));
    if (n == 1) {
      final t = Txn(
        _newId(),
        name,
        categoryId,
        amount,
        kind,
        date,
        accountId: accountId,
        isCard: isCard,
        subId: subId,
      );
      _items.add(t);
      return [t];
    }
    final split = amountIsTotal && !recurring;
    final totalCents = (amount * 100).round() * (split ? 1 : n);
    final perCents = split ? totalCents ~/ n : (amount * 100).round();
    final group = _newId();
    final created = <Txn>[];
    for (var k = 0; k < n; k++) {
      final cents = (split && k == n - 1)
          ? totalCents - perCents * (n - 1)
          : perCents;
      created.add(
        Txn(
          k == 0 ? group : _newId(),
          name,
          categoryId,
          cents / 100,
          kind,
          addMonths(date, k),
          accountId: accountId,
          isCard: isCard,
          inst: k + 1,
          instTotal: n,
          subId: subId,
          recurring: recurring,
          group: group,
        ),
      );
    }
    _items.addAll(created);
    return created;
  }

  void _saveTxns(Iterable<Txn> l) => _commit((db, uid) => _txnRepo.saveAll(db, uid, l));

  /// Returns why it was not added, or null when it was.
  String? add({
    required String title,
    required String categoryId,
    String? subId,
    required double amount,
    required Kind kind,
    required DateTime date,
    required String accountId,
    bool isCard = false,
    int installments = 1,
    bool amountIsTotal = true,
    bool recurring = false,
  }) {
    final before = [..._items];
    final created = _create(
      title: title,
      categoryId: categoryId,
      subId: subId,
      amount: amount,
      kind: kind,
      date: date,
      accountId: accountId,
      isCard: isCard,
      count: installments,
      amountIsTotal: amountIsTotal,
      recurring: recurring,
    );
    final problem = _undoIfGoalNegative(before, adding: true);
    if (problem != null) return problem;
    _saveTxns(created);
    month = DateTime(DateTime.now().year, DateTime.now().month);
    notifyListeners();
    return null;
  }

  /// Adds multiple transactions in one batch and jumps to the most recent imported month.
  /// All or nothing: returns why nothing was added, or null when everything was.
  String? addBatch(
    List<({
      String title,
      String categoryId,
      String? subId,
      double amount,
      Kind kind,
      DateTime date,
      String accountId,
      bool isCard,
    })> entries,
  ) {
    if (entries.isEmpty) return null;
    final before = [..._items];
    DateTime? latest;
    final created = <Txn>[];
    for (final e in entries) {
      created.addAll(_create(
        title: e.title,
        categoryId: e.categoryId,
        subId: e.subId,
        amount: e.amount,
        kind: e.kind,
        date: e.date,
        accountId: e.accountId,
        isCard: e.isCard,
      ));
      if (latest == null || e.date.isAfter(latest)) latest = e.date;
    }
    final problem = _undoIfGoalNegative(before, adding: true);
    if (problem != null) return problem;
    _saveTxns(created);
    if (latest != null) {
      final m = DateTime(latest.year, latest.month);
      month = m.isAfter(lastMonth) ? lastMonth : m;
    }
    notifyListeners();
    return null;
  }

  /// True when an entry with the same day, amount and kind already exists in the store.
  bool hasSimilarTxn(DateTime date, double amount, Kind kind) {
    final cents = (amount * 100).round();
    return _items.any(
      (t) =>
          t.kind == kind &&
          t.date.year == date.year &&
          t.date.month == date.month &&
          t.date.day == date.day &&
          (t.amount * 100).round() == cents,
    );
  }

  Txn? byId(int id) {
    for (final t in _items) {
      if (t.id == id) return t;
    }
    return null;
  }

  /// Entries of the same series as [t] from [t] onward (just [t] when it is not part of a series).
  List<Txn> _scope(Txn t, bool following) => (following && t.group != null)
      ? _items.where((e) => e.group == t.group && e.inst >= t.inst).toList()
      : [t];

  /// How many entries a "this and the next ones" change would touch.
  int followingCount(Txn t) => _scope(t, true).length;

  /// Replaces [updated] (matched by id). With [following], the same fields are applied to the next
  /// entries of its series too; the date moves them month by month.
  /// Returns why it was not changed, or null when it was.
  String? update(Txn updated, {bool following = false}) {
    final old = byId(updated.id);
    if (old == null) return null;
    final before = [..._items];
    final changed = <Txn>[];
    for (final e in _scope(old, following)) {
      final i = _items.indexWhere((x) => x.id == e.id);
      final date = updated.date == old.date
          ? e.date
          : addMonths(updated.date, e.inst - old.inst);
      changed.add(_items[i] = e.copyWith(
        title: updated.title,
        categoryId: updated.categoryId,
        subId: updated.subId,
        amount: updated.amount,
        kind: updated.kind,
        date: date,
        accountId: updated.accountId,
        isCard: updated.isCard,
      ));
    }
    final problem = _undoIfGoalNegative(before);
    if (problem != null) return problem;
    _saveTxns(changed);
    notifyListeners();
    return null;
  }

  /// Returns why it was not removed, or null when it was.
  String? remove(Txn t, {bool following = false}) {
    final before = [..._items];
    final ids = _scope(t, following).map((e) => e.id).toSet();
    _items.removeWhere((e) => ids.contains(e.id));
    final problem = _undoIfGoalNegative(before);
    if (problem != null) return problem;
    _commit((db, uid) => _txnRepo.deleteAll(db, uid, ids));
    if (month.isAfter(lastMonth)) month = lastMonth;
    notifyListeners();
    return null;
  }

  /// Copies a single entry to today. Returns why it was not copied, or null when it was.
  String? duplicate(Txn t) {
    final before = [..._items];
    final n = DateTime.now();
    final copy = Txn(
      _newId(),
      t.title,
      t.categoryId,
      t.amount,
      t.kind,
      DateTime(n.year, n.month, n.day),
      accountId: t.accountId,
      isCard: t.isCard,
      subId: t.subId,
    );
    _items.add(copy);
    final problem = _undoIfGoalNegative(before, adding: true);
    if (problem != null) return problem;
    _saveTxns([copy]);
    notifyListeners();
    return null;
  }
}

/// Maximum number of installments / monthly repetitions.
const maxInstallments = 120;

Color kindColor(Kind k) => k == Kind.expense ? C.accent : C.green;
