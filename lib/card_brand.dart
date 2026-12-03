import 'package:flutter/material.dart';

import 'theme.dart';

/// A card brand: how its numbers start and how they are grouped when printed.
enum CardBrand {
  elo('Elo', r'^(4011|438935|45141[67]|4576|5041|506[67]|509|627780|636297|636368|650|6516|6550)'),
  hipercard('Hipercard', r'^606282'),
  amex('American Express', r'^3[47]', [4, 6, 5]),
  visa('Visa', r'^4'),
  mastercard('Mastercard', r'^(5[1-5]|2[2-7])'),
  discover('Discover', r'^(6011|65|64[4-9])'),
  unknown('Cartão', r'^');

  final String label, pattern;
  final List<int> groups;
  const CardBrand(this.label, this.pattern, [this.groups = const [4, 4, 4, 4]]);

  int get length => groups.fold(0, (s, g) => s + g);

  static CardBrand of(String digits) => values.firstWhere((b) => RegExp(b.pattern).hasMatch(digits));

  static CardBrand byName(String name) => values.firstWhere((b) => b.name == name, orElse: () => unknown);

  /// "4242424242" becomes ["4242", "4242", "42"].
  List<String> split(String digits) {
    final out = <String>[];
    var at = 0;
    for (final g in groups) {
      if (at >= digits.length) break;
      out.add(digits.substring(at, (at + g).clamp(0, digits.length)));
      at += g;
    }
    return out;
  }
}

/// The check digit every real card number has (Luhn), so typing mistakes are noticed.
bool validCardNumber(String digits) {
  var sum = 0;
  for (var i = 0; i < digits.length; i++) {
    var d = int.parse(digits[digits.length - 1 - i]);
    if (i.isOdd) {
      d *= 2;
      if (d > 9) d -= 9;
    }
    sum += d;
  }
  return sum % 10 == 0;
}

/// Problem with an MMYY expiry, or null when it is fine (or not complete yet).
String? expiryProblem(String digits, DateTime now) {
  if (digits.length < 4) return null;
  final month = int.parse(digits.substring(0, 2)), year = 2000 + int.parse(digits.substring(2));
  if (month < 1 || month > 12) return 'Esse mês não existe';
  if (year * 12 + month < now.year * 12 + now.month) return 'Este cartão está vencido';
  return null;
}

/// Small drawing of the brand (32 x 20).
class BrandMark extends StatelessWidget {
  final CardBrand brand;
  const BrandMark(this.brand, {super.key});

  static Widget _box(Color color, Widget child, {bool border = false}) => Container(
    width: 32,
    height: 20,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(3.5),
      border: border ? Border.all(color: const Color(0xFFE0E0E3)) : null,
    ),
    child: FittedBox(child: child),
  );

  static Widget _word(String text, Color color, {bool italic = false}) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 3),
    child: Text(
      text,
      textScaler: TextScaler.noScaling,
      style: TextStyle(
        color: color,
        fontSize: 8,
        height: 1.1,
        fontWeight: FontWeight.w800,
        fontStyle: italic ? FontStyle.italic : FontStyle.normal,
      ),
    ),
  );

  static Widget _dot(Color color) => Container(
    width: 11,
    height: 11,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );

  @override
  Widget build(BuildContext context) => switch (brand) {
    CardBrand.visa => _box(Colors.white, _word('VISA', const Color(0xFF1A1F71), italic: true), border: true),
    CardBrand.mastercard => _box(
      const Color(0xFF232326),
      SizedBox(
        width: 17,
        height: 11,
        child: Stack(
          children: [
            _dot(const Color(0xFFEB001B)),
            Positioned(left: 6, child: _dot(const Color(0xE6F79E1B))),
          ],
        ),
      ),
    ),
    CardBrand.amex => _box(const Color(0xFF1F72CD), _word('AMEX', Colors.white)),
    CardBrand.elo => _box(const Color(0xFF111111), _word('elo', Colors.white)),
    CardBrand.hipercard => _box(const Color(0xFFB3131B), _word('HIPER', Colors.white, italic: true)),
    CardBrand.discover => _box(Colors.white, _word('DISC', const Color(0xFF231F20)), border: true),
    CardBrand.unknown => SizedBox(
      width: 32,
      height: 20,
      child: Icon(Icons.credit_card_rounded, size: 20, color: C.muted),
    ),
  };
}
