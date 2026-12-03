import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// Opens the SQLite file and creates its tables the first time the app runs.
class AppDatabase {
  static const fileName = 'infinance.db';
  static const version = 2;

  final Database db;
  AppDatabase._(this.db);

  /// [factory] and [path] are only passed by the automated tests.
  static Future<AppDatabase> open({DatabaseFactory? factory, String? path}) async {
    final f = factory ?? databaseFactory;
    final file = path ?? p.join(await f.getDatabasesPath(), fileName);
    final db = await f.openDatabase(
      file,
      options: OpenDatabaseOptions(
        version: version,
        // SQLite only checks foreign keys when asked to.
        onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
        onCreate: (db, _) async {
          for (final sql in _schema) {
            await db.execute(sql);
          }
        },
        // Version 2 added these columns; the data already saved stays as it is.
        onUpgrade: (db, from, _) async {
          if (from < 2) {
            for (final column in const ['brand', 'last4', 'expiry']) {
              await db.execute("ALTER TABLE cards ADD COLUMN $column TEXT NOT NULL DEFAULT ''");
            }
          }
        },
      ),
    );
    return AppDatabase._(db);
  }

  Future<void> close() => db.close();

  /// Every row belongs to one user, so ids only have to be unique inside that user's data.
  static const _schema = [
    '''
    CREATE TABLE users (
      id             INTEGER PRIMARY KEY AUTOINCREMENT,
      name           TEXT NOT NULL,
      email          TEXT NOT NULL UNIQUE COLLATE NOCASE,
      password_hash  TEXT NOT NULL,
      photo          BLOB,
      fav_account_id TEXT NOT NULL DEFAULT '',
      fav_card_id    TEXT NOT NULL DEFAULT '',
      created_at     TEXT NOT NULL
    )''',
    // Who is signed in on this phone: at most one row.
    '''
    CREATE TABLE session (
      id      INTEGER PRIMARY KEY CHECK (id = 1),
      user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE
    )''',
    '''
    CREATE TABLE accounts (
      user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
      id      TEXT NOT NULL,
      name    TEXT NOT NULL,
      initial REAL NOT NULL,
      PRIMARY KEY (user_id, id)
    )''',
    // Only the last 4 digits: the full number and the security code are never saved.
    '''
    CREATE TABLE cards (
      user_id      INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
      id           TEXT NOT NULL,
      name         TEXT NOT NULL,
      closing_day  INTEGER NOT NULL CHECK (closing_day BETWEEN 1 AND 28),
      credit_limit REAL NOT NULL,
      brand        TEXT NOT NULL DEFAULT '',
      last4        TEXT NOT NULL DEFAULT '',
      expiry       TEXT NOT NULL DEFAULT '',
      PRIMARY KEY (user_id, id)
    )''',
    '''
    CREATE TABLE goals (
      user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
      id      TEXT NOT NULL,
      name    TEXT NOT NULL,
      target  REAL NOT NULL,
      base    REAL NOT NULL,
      icon    INTEGER NOT NULL,
      due     TEXT,
      label   TEXT,
      PRIMARY KEY (user_id, id)
    )''',
    // account_id holds a card id when is_card = 1, so it cannot be a foreign key.
    '''
    CREATE TABLE transactions (
      user_id     INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
      id          INTEGER NOT NULL,
      title       TEXT NOT NULL,
      category_id TEXT NOT NULL,
      sub_id      TEXT,
      amount      REAL NOT NULL,
      kind        TEXT NOT NULL CHECK (kind IN ('expense', 'income')),
      date        TEXT NOT NULL,
      account_id  TEXT NOT NULL,
      is_card     INTEGER NOT NULL,
      inst        INTEGER NOT NULL,
      inst_total  INTEGER NOT NULL,
      recurring   INTEGER NOT NULL,
      series      INTEGER,
      PRIMARY KEY (user_id, id)
    )''',
    'CREATE INDEX idx_transactions_date ON transactions (user_id, date)',
  ];
}
