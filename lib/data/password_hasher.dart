import 'dart:convert';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// Turns a password into a code that can be checked but not reversed (PBKDF2-HMAC-SHA256).
/// The salt makes equal passwords look different; the many rounds make guessing slow.
///
/// Stored as `rounds$salt$hash`.
class PasswordHasher {
  static const _rounds = 100000;

  const PasswordHasher();

  Future<String> hash(String password) async {
    final rnd = Random.secure();
    final salt = Uint8List.fromList(List.generate(16, (_) => rnd.nextInt(256)));
    final key = await _derive(password, salt, _rounds);
    return '$_rounds\$${base64Encode(salt)}\$${base64Encode(key)}';
  }

  Future<bool> verify(String password, String stored) async {
    final parts = stored.split(r'$');
    if (parts.length != 3) return false;
    final expected = base64Decode(parts[2]);
    final key = await _derive(password, base64Decode(parts[1]), int.parse(parts[0]));
    if (key.length != expected.length) return false;
    // Compares every byte, so the time taken gives no hint about the password.
    var diff = 0;
    for (var i = 0; i < key.length; i++) {
      diff |= key[i] ^ expected[i];
    }
    return diff == 0;
  }

  /// Runs on another thread so the screen doesn't freeze.
  static Future<Uint8List> _derive(String password, Uint8List salt, int rounds) => Isolate.run(() {
    final hmac = Hmac(sha256, utf8.encode(password));
    // One 32-byte block is enough: it is the size of the key we keep.
    var u = hmac.convert([...salt, 0, 0, 0, 1]).bytes;
    final out = Uint8List.fromList(u);
    for (var i = 1; i < rounds; i++) {
      u = hmac.convert(u).bytes;
      for (var j = 0; j < out.length; j++) {
        out[j] ^= u[j];
      }
    }
    return out;
  });
}
