import 'dart:math';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import 'theme.dart';

/// A damped spring (mass 1) that runs towards [target].
class Spring {
  double x, v = 0, target;
  final double stiffness, damping;
  Spring(this.x, this.stiffness, this.damping) : target = x;

  void step(double dt, bool still) {
    // With animations reduced on the phone there is no bounce.
    final c = still ? 2 * sqrt(stiffness) : damping;
    v += (-stiffness * (x - target) - c * v) * dt;
    x += v * dt;
  }
}

/// "Loading to success" (designbookmark.com), rebuilt in Flutter with its springs: the button
/// closes into a spinner, opens into a green pill and a check is drawn.
class SaveButton extends StatefulWidget {
  final String label, doneLabel;

  /// Does the work. False = nothing was saved, so the button goes back to the start.
  final Future<bool> Function() onSave;

  /// Checked before the animation starts; false = don't start (the form shows the error).
  final bool Function()? validate;

  /// Called after "Salvo!" was shown, usually to close the screen.
  final VoidCallback? onDone;

  const SaveButton({
    super.key,
    this.label = 'Salvar',
    this.doneLabel = 'Salvo!',
    required this.onSave,
    this.validate,
    this.onDone,
  });

  @override
  State<SaveButton> createState() => _SaveButtonState();
}

enum _State { idle, loading, done }

class _SaveButtonState extends State<SaveButton> with SingleTickerProviderStateMixin {
  static const _height = 52.0;
  static const _minLoading = Duration(milliseconds: 1200), _showDone = Duration(milliseconds: 1400);

  // Width goes from 1 (full) to 0 (circle); the green pill is in between.
  final _width = Spring(1, 300, 22), _text = Spring(1, 400, 30), _spin = Spring(0, 300, 28);
  final _done = Spring(0, 220, 20), _green = Spring(0, 200, 30), _check = Spring(0, 120, 20);
  late final List<Spring> _all = [_width, _text, _spin, _done, _green, _check];
  late final Ticker _ticker;
  Duration _last = Duration.zero;
  double _turns = 0;
  _State _state = _State.idle;
  bool _still = false;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_tick);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = MediaQuery.disableAnimationsOf(context);
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  void _tick(Duration now) {
    final dt = min((now - _last).inMicroseconds / 1e6, 1 / 30);
    _last = now;
    setState(() {
      _turns += dt * 1.4;
      for (var k = 0; k < 4; k++) {
        for (final s in _all) {
          s.step(dt / 4, _still);
        }
      }
    });
    if (_state == _State.idle && _all.every((s) => (s.x - s.target).abs() < 0.001 && s.v.abs() < 0.01)) {
      _ticker.stop();
    }
  }

  Future<void> _go() async {
    if (_state != _State.idle || !(widget.validate?.call() ?? true)) return;
    FocusScope.of(context).unfocus();
    HapticFeedback.selectionClick();
    _state = _State.loading;
    _text.target = _width.target = 0;
    _spin.target = 1;
    if (!_ticker.isActive) {
      _last = Duration.zero;
      _ticker.start();
    }

    final results = await Future.wait<Object?>([
      widget.onSave().catchError((Object _) => false),
      Future<void>.delayed(_minLoading),
    ]);
    if (!mounted) return;
    _spin.target = 0;
    if (results.first != true) return _reset();
    HapticFeedback.mediumImpact();
    _state = _State.done;
    _width.target = 0.45;
    _green.target = _done.target = 1;
    await Future<void>.delayed(const Duration(milliseconds: 150));
    if (!mounted) return;
    _check.target = 1;
    await Future<void>.delayed(_showDone);
    if (!mounted) return;
    widget.onDone == null ? _reset() : widget.onDone!();
  }

  void _reset() {
    _state = _State.idle;
    _done.target = _green.target = _check.target = 0;
    _width.target = _text.target = 1;
  }

  static double _unit(double v) => v.clamp(0.0, 1.0);

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    liveRegion: true,
    label: switch (_state) {
      _State.idle => widget.label,
      _State.loading => 'Salvando',
      _State.done => widget.doneLabel,
    },
    excludeSemantics: true,
    onTap: _go,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _go,
      child: SizedBox(
        height: _height,
        child: LayoutBuilder(
          builder: (context, box) => Center(
            child: Container(
              width: lerpDouble(_height, box.maxWidth, _width.x)!.clamp(_height * 0.8, box.maxWidth),
              height: _height,
              clipBehavior: Clip.hardEdge,
              decoration: BoxDecoration(
                color: Color.lerp(C.ink, C.green, _unit(_green.x)),
                borderRadius: BorderRadius.circular(_height / 2),
              ),
              child: OverflowBox(
                minWidth: 0,
                maxWidth: box.maxWidth,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    _layer(
                      _text.x,
                      14,
                      Text(
                        widget.label,
                        style: TextStyle(color: C.onInk, fontWeight: FontWeight.w600),
                      ),
                    ),
                    Opacity(
                      opacity: _unit(_spin.x),
                      child: Transform.rotate(
                        angle: _turns * 2 * pi,
                        child: Transform.scale(
                          scale: 0.6 + 0.4 * _spin.x.clamp(0.0, 1.2),
                          child: CustomPaint(
                            size: const Size.square(24),
                            painter: _SpinnerPainter(C.onInk),
                          ),
                        ),
                      ),
                    ),
                    _layer(
                      _done.x,
                      12,
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          CustomPaint(size: const Size.square(22), painter: CheckPainter(_unit(_check.x))),
                          const SizedBox(width: 8),
                          Text(
                            widget.doneLabel,
                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  /// Content that fades while moving up into place.
  Widget _layer(double v, double dy, Widget child) => Opacity(
    opacity: _unit(v),
    child: Transform.translate(offset: Offset(0, (1 - v) * dy), child: child),
  );
}

class _SpinnerPainter extends CustomPainter {
  final Color color;
  const _SpinnerPainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(2);
    canvas.drawArc(
      rect,
      0.1 * 2 * pi,
      0.75 * 2 * pi,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.6
        ..shader = SweepGradient(
          colors: [color.withValues(alpha: 0), color, color.withValues(alpha: 0)],
          stops: const [0.1, 0.85, 0.85],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(_SpinnerPainter old) => old.color != color;
}

/// Draws the first [progress] (0..1) of a check mark.
class CheckPainter extends CustomPainter {
  final double progress;
  const CheckPainter(this.progress);

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0) return;
    final k = size.width / 24;
    final path = Path()
      ..moveTo(5 * k, 12.5 * k)
      ..lineTo(9.5 * k, 17 * k)
      ..lineTo(19 * k, 7.5 * k);
    final m = path.computeMetrics().first;
    canvas.drawPath(
      m.extractPath(0, m.length * progress),
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5 * k
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(CheckPainter old) => old.progress != progress;
}
