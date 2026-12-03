import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'card_brand.dart';
import 'store.dart';
import 'theme.dart';
import 'widgets.dart';

/// "Card folder" (beui.dev) rebuilt in Flutter: a card tucked into a folder. A tap lifts the card
/// while the folder folds down; the eye shows or hides the limit.
class CardFolder extends StatefulWidget {
  final CardAcct card;
  final double spent;
  final bool favorite;
  final Color color;
  final VoidCallback onFavorite;
  const CardFolder({
    super.key,
    required this.card,
    required this.spent,
    required this.favorite,
    required this.color,
    required this.onFavorite,
  });

  @override
  State<CardFolder> createState() => _CardFolderState();
}

class _CardFolderState extends State<CardFolder> with SingleTickerProviderStateMixin {
  static const _curve = Cubic(0.77, 0, 0.175, 1);
  late final AnimationController _c;
  late final CurvedAnimation _a;
  bool _open = false, _visible = false, _down = false;

  @override
  void initState() {
    super.initState();
    _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 280));
    _a = CurvedAnimation(parent: _c, curve: _curve, reverseCurve: _curve.flipped);
  }

  @override
  void dispose() {
    _a.dispose();
    _c.dispose();
    super.dispose();
  }

  void _toggle() {
    HapticFeedback.selectionClick();
    setState(() => _open = !_open);
    if (MediaQuery.disableAnimationsOf(context)) {
      _c.value = _open ? 1 : 0;
    } else {
      _open ? _c.forward() : _c.reverse();
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.card;
    return AspectRatio(
      aspectRatio: 1029 / 592,
      child: LayoutBuilder(
        builder: (context, box) => Semantics(
          button: true,
          label: '${_open ? 'Fechar' : 'Abrir'} ${c.name}${c.last4.isEmpty ? '' : ', final ${c.last4}'}',
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (_) => setState(() => _down = true),
            onTapUp: (_) => setState(() => _down = false),
            onTapCancel: () => setState(() => _down = false),
            onTap: _toggle,
            child: AnimatedScale(
              scale: _down ? 0.96 : 1,
              duration: const Duration(milliseconds: 120),
              child: AnimatedBuilder(
                animation: _a,
                builder: (context, _) => _layers(box.maxWidth, box.maxHeight, _a.value),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Back of the folder, card, front of the folder. [t]: 0 = closed, 1 = open.
  Widget _layers(double w, double h, double t) {
    final lift = sin(pi * t);
    final opacity = t < 0.76 ? 1.0 : ((1 - t) / 0.24).clamp(0.0, 1.0);
    final side = w * 0.047, backTop = h * 0.1, cardH = (w - side * 2) / 1.586;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned(
          left: 0,
          right: 0,
          top: backTop,
          bottom: 0,
          child: Opacity(
            opacity: opacity,
            child: Transform.translate(
              offset: Offset(0, (h - backTop) * 0.18 * t),
              child: Transform.scale(
                alignment: Alignment.bottomCenter,
                scaleX: 1,
                scaleY: 1 - 0.82 * t,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: C.surface,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: C.ink.withValues(alpha: 0.1)),
                  ),
                ),
              ),
            ),
          ),
        ),
        Positioned(
          left: side,
          right: side,
          top: 0,
          height: cardH,
          child: Transform.translate(
            offset: Offset(0, -0.08 * lift * cardH),
            child: Transform.scale(
              alignment: Alignment.bottomCenter,
              scale: 1 + 0.01 * lift,
              child: _Scaled(
                width: 320,
                height: 320 / 1.586,
                child: _CardFace(
                  card: widget.card,
                  spent: widget.spent,
                  favorite: widget.favorite,
                  color: widget.color,
                  onFavorite: widget.onFavorite,
                ),
              ),
            ),
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          top: h / 2,
          bottom: 0,
          child: IgnorePointer(
            ignoring: _open,
            child: ExcludeSemantics(
              excluding: _open,
              child: Opacity(
                opacity: opacity,
                child: Transform.translate(
                  offset: Offset(0, h / 2 * 0.18 * t),
                  child: Transform(
                    alignment: Alignment.bottomCenter,
                    transform: Matrix4.identity()
                      ..setEntry(3, 2, -1 / 1200)
                      ..rotateX(-72 * pi / 180 * t),
                    child: _Scaled(width: 350, height: 350 * 592 / 1029 / 2, child: _front()),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _front() {
    final c = widget.card;
    return CustomPaint(
      painter: _FrontPainter(C.surface, C.ink),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 6, 18, 14),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // One on each side, so neither lands on the dip in the middle.
                _eye(),
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: _info('VALIDADE', Text(c.expiry.isEmpty ? '—' : c.expiry, style: _value)),
                ),
                const Spacer(),
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: _info('LIMITE', DigitSwap(_visible ? brl(c.limit) : 'R\$ ••••', up: _visible, style: _value)),
                ),
              ],
            ),
            Row(
              children: [
                Expanded(
                  child: Text(
                    c.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: T.body.copyWith(fontSize: 17),
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  c.last4.isEmpty ? '••••' : '•••• ${c.last4}',
                  style: T.small.copyWith(letterSpacing: 1, color: C.ink),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _eye() => Semantics(
    button: true,
    label: _visible ? 'Esconder limite' : 'Mostrar limite',
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        HapticFeedback.selectionClick();
        setState(() => _visible = !_visible);
      },
      child: SizedBox.square(
        dimension: 40,
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 300),
          transitionBuilder: (w, a) => FadeTransition(
            opacity: a,
            child: ScaleTransition(scale: Tween(begin: 0.25, end: 1.0).animate(a), child: w),
          ),
          child: Icon(
            _visible ? Icons.visibility_off_outlined : Icons.visibility_outlined,
            key: ValueKey(_visible),
            size: 18,
            color: C.muted,
          ),
        ),
      ),
    ),
  );

  TextStyle get _value => T.small.copyWith(
    fontSize: 12,
    fontWeight: FontWeight.w600,
    color: C.ink,
    fontFeatures: const [FontFeature.tabularFigures()],
  );

  Widget _info(String label, Widget value) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: T.small.copyWith(fontSize: 10, letterSpacing: 1.1)),
      value,
    ],
  );
}

/// Lays [child] out at a fixed size and scales it to the space there is, like a drawing, so the
/// text always fits inside the card.
class _Scaled extends StatelessWidget {
  final double width, height;
  final Widget child;
  const _Scaled({required this.width, required this.height, required this.child});
  @override
  Widget build(BuildContext context) => MediaQuery.withNoTextScaling(
    child: FittedBox(fit: BoxFit.fill, child: SizedBox(width: width, height: height, child: child)),
  );
}

class _CardFace extends StatelessWidget {
  final CardAcct card;
  final double spent;
  final bool favorite;
  final Color color;
  final VoidCallback onFavorite;
  const _CardFace({
    required this.card,
    required this.spent,
    required this.favorite,
    required this.color,
    required this.onFavorite,
  });

  static Widget _item(String label, String value, {bool end = false}) => Column(
    crossAxisAlignment: end ? CrossAxisAlignment.end : CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(label, style: const TextStyle(fontSize: 10.5, color: Color(0xCCFFFFFF))),
      Text(
        value,
        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Colors.white),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(18, 8, 6, 16),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: const Color(0x1AFFFFFF)),
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [color, Color.lerp(color, Colors.black, 0.35)!],
      ),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            if (card.cardBrand != CardBrand.unknown) ...[
              BrandMark(card.cardBrand),
              const SizedBox(width: 10),
            ],
            Expanded(
              child: Text(
                card.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Colors.white),
              ),
            ),
            Semantics(
              button: true,
              label: favorite ? 'Cartão favorito' : 'Tornar favorito',
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  HapticFeedback.selectionClick();
                  onFavorite();
                },
                child: SizedBox.square(
                  dimension: 44,
                  child: AnimatedSwitcher(
                    duration: Motion.fast,
                    transitionBuilder: (w, a) => ScaleTransition(scale: a, child: w),
                    child: Icon(
                      favorite ? Icons.star_rounded : Icons.star_border_rounded,
                      key: ValueKey(favorite),
                      size: 24,
                      color: favorite ? const Color(0xFFFFC83D) : const Color(0xCCFFFFFF),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        const Spacer(),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            '••••  ••••  ••••  ${card.last4.isEmpty ? '••••' : card.last4}',
            style: const TextStyle(fontSize: 16, letterSpacing: 1.2, color: Colors.white),
          ),
        ),
        const Spacer(),
        Padding(
          padding: const EdgeInsets.only(right: 12),
          child: Row(
            children: [
              _item('Fecha', 'dia ${card.closingDay}'),
              const SizedBox(width: 16),
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: _item('Gasto no ciclo', brl(spent), end: true),
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

/// The folder's front: wavy top edge and a dashed seam.
class _FrontPainter extends CustomPainter {
  final Color fill, ink;
  const _FrontPainter(this.fill, this.ink);

  static final _shape = Path()
    ..moveTo(0, 17)
    ..cubicTo(15, 7, 31, 4, 49, 4)
    ..lineTo(87, 4)
    ..cubicTo(110, 4, 126, 17, 144, 32)
    ..lineTo(158, 44)
    ..cubicTo(176, 59, 206, 59, 225, 43)
    ..lineTo(240, 30)
    ..cubicTo(257, 16, 271, 4, 295, 4)
    ..lineTo(335, 4)
    ..cubicTo(354, 4, 370, 8, 384, 18)
    ..lineTo(384, 94)
    ..cubicTo(384, 103, 377, 110, 368, 110)
    ..lineTo(16, 110)
    ..cubicTo(7, 110, 0, 103, 0, 94)
    ..close();

  static final _seam = Path()
    ..moveTo(10, 21)
    ..cubicTo(22, 13, 35, 11, 51, 11)
    ..lineTo(85, 11)
    ..cubicTo(105, 11, 120, 23, 137, 37)
    ..lineTo(153, 50)
    ..cubicTo(175, 68, 208, 68, 231, 49)
    ..lineTo(246, 36)
    ..cubicTo(262, 23, 275, 11, 297, 11)
    ..lineTo(333, 11)
    ..cubicTo(350, 11, 363, 14, 374, 22)
    ..lineTo(374, 89)
    ..cubicTo(374, 97, 369, 101, 360, 101)
    ..lineTo(24, 101)
    ..cubicTo(15, 101, 10, 96, 10, 89)
    ..close();

  @override
  void paint(Canvas canvas, Size size) {
    final m = Matrix4.diagonal3Values(size.width / 384, size.height / 110, 1).storage;
    final shape = _shape.transform(m);
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawPath(shape, Paint()..color = fill);
    canvas.drawPath(shape, line..color = ink.withValues(alpha: 0.12));
    line.color = ink.withValues(alpha: 0.22);
    for (final metric in _seam.transform(m).computeMetrics()) {
      for (var d = 0.0; d < metric.length; d += 10) {
        canvas.drawPath(metric.extractPath(d, min(d + 5, metric.length)), line);
      }
    }
  }

  @override
  bool shouldRepaint(_FrontPainter old) => old.fill != fill || old.ink != ink;
}

/// Text whose characters roll, one after the other, when the value changes.
class DigitSwap extends StatefulWidget {
  final String value;
  final bool up;
  final TextStyle style;
  const DigitSwap(this.value, {super.key, required this.up, required this.style});

  @override
  State<DigitSwap> createState() => _DigitSwapState();
}

class _DigitSwapState extends State<DigitSwap> with SingleTickerProviderStateMixin {
  static const _each = 0.18, _stagger = 0.006, _ease = Cubic(0.16, 1, 0.3, 1);
  late final AnimationController _c;
  String? _old;

  double get _total => _each + _stagger * max(widget.value.length, _old?.length ?? 0);

  @override
  void initState() {
    super.initState();
    _c = AnimationController(vsync: this, value: 1);
  }

  @override
  void didUpdateWidget(DigitSwap old) {
    super.didUpdateWidget(old);
    if (old.value == widget.value) return;
    _old = old.value;
    _c.duration = Duration(microseconds: (_total * 1e6).round());
    if (MediaQuery.disableAnimationsOf(context)) {
      _c.value = 1;
    } else {
      _c.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: widget.value,
    excludeSemantics: true,
    child: ClipRect(
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, _) => Stack(
          children: [
            _row(widget.value, true),
            if (_old != null && _c.value < 1) _row(_old!, false),
          ],
        ),
      ),
    ),
  );

  Widget _row(String text, bool entering) {
    final dir = widget.up ? 1.0 : -1.0;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < text.length; i++)
          Builder(
            builder: (_) {
              final t = _ease.transform(((_c.value * _total - i * _stagger) / _each).clamp(0.0, 1.0));
              return Opacity(
                opacity: entering ? t : 1 - t,
                child: FractionalTranslation(
                  translation: Offset(0, dir * 0.45 * (entering ? 1 - t : -t)),
                  child: Text(text[i], style: widget.style),
                ),
              );
            },
          ),
      ],
    );
  }
}
