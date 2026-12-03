import 'dart:typed_data';

import 'package:sqflite/sqflite.dart';

import 'password_hasher.dart';

/// A user row, without the password.
class AppUser {
  final int id;
  final String name, email, favAccountId, favCardId;
  final Uint8List? photo;
  const AppUser(this.id, this.name, this.email, {this.favAccountId = '', this.favCardId = '', this.photo});

  factory AppUser.fromRow(Map<String, Object?> r) => AppUser(
    r['id'] as int,
    r['name'] as String,
    r['email'] as String,
    favAccountId: r['fav_account_id'] as String,
    favCardId: r['fav_card_id'] as String,
    photo: r['photo'] as Uint8List?,
  );
}

/// A problem to show to the person using the app, already in Portuguese.
class AuthException implements Exception {
  final String message;
  const AuthException(this.message);
}

/// Sign-up, sign-in and the saved session, all in the local database.
class AuthService {
  final Database _db;
  final PasswordHasher _hasher;
  AuthService(this._db, [this._hasher = const PasswordHasher()]);

  static const minPassword = 6;
  static final _emailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  /// Whoever was signed in when the app was last closed.
  Future<AppUser?> currentUser() async {
    final rows = await _db.rawQuery('SELECT u.* FROM users u JOIN session s ON s.user_id = u.id');
    return rows.isEmpty ? null : AppUser.fromRow(rows.first);
  }

  /// [setup] writes the first data of the account; if it fails, the account is not created.
  Future<AppUser> signUp(
    String name,
    String email,
    String password, {
    Future<void> Function(DatabaseExecutor tx, int userId)? setup,
  }) async {
    final mail = email.trim().toLowerCase();
    if (!_emailPattern.hasMatch(mail)) throw const AuthException('E-mail inválido');
    if (password.length < minPassword) {
      throw const AuthException('Senha fraca: use ao menos $minPassword caracteres');
    }
    final hash = await _hasher.hash(password);
    try {
      return await _db.transaction((tx) async {
        final id = await tx.insert('users', {
          'name': name.trim(),
          'email': mail,
          'password_hash': hash,
          'created_at': DateTime.now().toIso8601String(),
        });
        await setup?.call(tx, id);
        await _remember(tx, id);
        return AppUser(id, name.trim(), mail);
      });
    } on DatabaseException catch (e) {
      if (e.isUniqueConstraintError()) throw const AuthException('Já existe uma conta com este e-mail');
      rethrow;
    }
  }

  /// Same message for a wrong e-mail or password, so nobody can find out who has an account.
  Future<AppUser> signIn(String email, String password) async {
    final rows = await _db.query('users', where: 'email = ?', whereArgs: [email.trim().toLowerCase()]);
    if (rows.isEmpty || !await _hasher.verify(password, rows.first['password_hash'] as String)) {
      throw const AuthException('E-mail ou senha incorretos');
    }
    final user = AppUser.fromRow(rows.first);
    await _remember(_db, user.id);
    return user;
  }

  Future<void> signOut() => _db.delete('session');

  /// The current password is asked again before changing it.
  Future<void> changePassword(int userId, String current, String next) async {
    if (next.length < minPassword) {
      throw const AuthException('A nova senha precisa ter ao menos $minPassword caracteres');
    }
    final rows = await _db.query('users', columns: ['password_hash'], where: 'id = ?', whereArgs: [userId]);
    if (rows.isEmpty || !await _hasher.verify(current, rows.first['password_hash'] as String)) {
      throw const AuthException('Senha atual incorreta');
    }
    await _db.update('users', {'password_hash': await _hasher.hash(next)}, where: 'id = ?', whereArgs: [userId]);
  }

  Future<void> _remember(DatabaseExecutor db, int userId) =>
      db.insert('session', {'id': 1, 'user_id': userId}, conflictAlgorithm: ConflictAlgorithm.replace);
}
