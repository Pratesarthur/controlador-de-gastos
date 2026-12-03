import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import 'save_button.dart' show CheckPainter;
import 'theme.dart';

/// Full-screen confirmation: the screen blurs and, in the middle, a button is squashed, becomes
/// a green circle with a "pop" and a check is drawn. Closes by itself (or on a tap).
///
/// [context] must outlive the screen that asked for it, so pass the navigator's own context when
/// closing a sheet at the same time.
Future<void> showSuccess(
  BuildContext context,
  String message, {
  IconData icon = Icons.lock_outline_rounded,
}) {
  HapticFeedback.mediumImpact();
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Fechar',
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 250),
    pageBuilder: (_, _, _) => _Success(message, icon),
    transitionBuilder: (_, a, _, child) {
      final v = Curves.easeOutCubic.transform(a.value);
      return BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 18 * v, sigmaY: 18 * v),
        child: Opacity(opacity: v, child: child),
      );
    },
  );
}

class _Success extends StatefulWidget {
  final String message;
  final IconData icon;
  const _Success(this.message, this.icon);
  @override
  State<_Success> createState() => _SuccessState();
}

class _SuccessState extends State<_Success> with SingleTickerProviderStateMixin {
  // Same timings (seconds) and springs as the remove button in Aimedget.
  static const _total = 1.9, _wait = 0.2, _squash = 0.09;
  static final _pop = SpringSimulation(
    const SpringDescription(mass: 1, stiffness: 520, damping: 20),
    0.9,
    1,
    2.5,
  );
  static final _morph = SpringSimulation(
    const SpringDescription(mass: 1, stiffness: 320, damping: 20),
    0,
    1,
    0,
  );
  static const _checkCurve = Cubic(0.65, 0, 0.35, 1);

  late final _clock = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1900),
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _clock.addStatusListener((s) {
      if (s != AnimationStatus.completed || !mounted) return;
      if (ModalRoute.of(context)?.isCurrent ?? false) Navigator.of(context).pop();
    });
    _clock.forward();
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  static double _prog(double t, double start, double dur) => ((t - start) / dur).clamp(0.0, 1.0);

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context); // phone set to reduce animations
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => Navigator.of(context).maybePop(),
      child: Material(
        color: C.bg.withValues(alpha: 0.45),
        child: Center(
          child: Semantics(
            liveRegion: true,
            label: widget.message,
            excludeSemantics: true,
            child: AnimatedBuilder(
              animation: _clock,
              builder: (_, _) => _frame(still ? _total : _clock.value * _total),
            ),
          ),
        ),
      ),
    );
  }

  Widget _frame(double time) {
    final t = time - _wait; // lets the blur arrive first
    final c = t - _squash; // since the button was released
    final scale = c < 0 ? 1 - 0.1 * _prog(t, 0, _squash) : _pop.x(c);
    final morph = c < 0 ? 0.0 : _morph.x(c);
    final text = Curves.easeOutCubic.transform(_prog(c, 0.2, 0.3));
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Transform.scale(
          scale: scale,
          child: Container(
            width: lerpDouble(136, 112, morph),
            height: 112,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: Color.lerp(C.track, C.green, _prog(c, 0, 0.18)),
              borderRadius: BorderRadius.circular(lerpDouble(28, 56, morph)!.clamp(0.0, 56.0)),
            ),
            child: Stack(
              alignment: Alignment.center,
              children: [
                Opacity(
                  opacity: 1 - _prog(c, 0, 0.2),
                  child: Icon(widget.icon, size: 46, color: C.ink),
                ),
                Opacity(
                  opacity: _prog(c, 0.12, 0.1),
                  child: CustomPaint(
                    size: const Size.square(64),
                    painter: CheckPainter(_checkCurve.transform(_prog(c, 0.16, 0.2))),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 22),
        Opacity(
          opacity: text,
          child: Transform.translate(
            offset: Offset(0, 8 * (1 - text)),
            child: Text(
              widget.message,
              textAlign: TextAlign.center,
              style: T.title.copyWith(fontSize: 22),
            ),
          ),
        ),
      ],
    );
  }
}
