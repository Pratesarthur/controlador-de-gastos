import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import 'card_brand.dart';
import 'theme.dart';

/// What the app keeps from a card. The full number never leaves [CardField].
class CardDetails {
  final CardBrand brand;
  final String last4, expiry; // expiry: MM/AA
  final int closingDay;
  const CardDetails(this.brand, this.last4, this.expiry, this.closingDay);
}

/// "Card field" (Kokonut UI, MIT licence) rebuilt in Flutter: the number is grouped like the brand
/// prints it and, once valid, slides away to its last four digits to make room for the rest.
/// The security code was replaced by the closing day, which is what this app needs.
class CardField extends StatefulWidget {
  /// Extra condition of the form (e.g. the card has a name).
  final bool formReady;

  /// False = nothing was saved.
  final Future<bool> Function(CardDetails card) onConfirm;
  final VoidCallback onDone;
  const CardField({super.key, required this.formReady, required this.onConfirm, required this.onDone});

  @override
  State<CardField> createState() => _CardFieldState();
}

enum _Status { idle, saving, saved }

class _CardFieldState extends State<CardField> with TickerProviderStateMixin {
  static const _ease = Cubic(0.23, 1, 0.32, 1);
  static const _fade = Duration(milliseconds: 200);

  final _number = TextEditingController(), _expiry = TextEditingController(), _day = TextEditingController();
  final _numberFocus = FocusNode();
  late final FocusNode _expiryFocus, _dayFocus;
  late final AnimationController _shake, _slide;
  bool _editing = true, _numberError = false, _wasCollapsed = false;
  _Status _status = _Status.idle;
  Timer? _typing;

  // A spring of 0.45 s with no bounce.
  static final _spring = SpringDescription.withDurationAndBounce(duration: const Duration(milliseconds: 450));

  String get _digits => _only(_number.text);
  String get _exp => _only(_expiry.text);
  CardBrand get _brand => CardBrand.of(_digits);
  bool get _numberDone => _digits.length == _brand.length && validCardNumber(_digits);
  bool get _collapsed => _numberDone && !_editing;
  String? get _expError => expiryProblem(_exp, DateTime.now());
  int get _dayValue => int.tryParse(_day.text) ?? 0;
  bool get _dayOk => _dayValue >= 1 && _dayValue <= 28;
  bool get _badDay => _day.text.length == 2 && !_dayOk;
  bool get _ready => widget.formReady && _numberDone && _exp.length == 4 && _expError == null && _dayOk;

  static String _only(String s) => s.replaceAll(RegExp(r'\D'), '');

  @override
  void initState() {
    super.initState();
    _shake = AnimationController(vsync: this, duration: const Duration(milliseconds: 360));
    _slide = AnimationController.unbounded(vsync: this);
    _expiryFocus = FocusNode(onKeyEvent: (_, e) => _stepBack(e, _expiry, _editNumber));
    _dayFocus = FocusNode(onKeyEvent: (_, e) => _stepBack(e, _day, _expiryFocus.requestFocus));
    for (final f in [_numberFocus, _expiryFocus, _dayFocus]) {
      f.addListener(_onFocus);
    }
  }

  @override
  void dispose() {
    _typing?.cancel();
    for (final f in [_numberFocus, _expiryFocus, _dayFocus]) {
      f.removeListener(_onFocus);
      f.dispose();
    }
    for (final c in [_number, _expiry, _day]) {
      c.dispose();
    }
    _shake.dispose();
    _slide.dispose();
    super.dispose();
  }

  void _onFocus() {
    if (!mounted) return;
    setState(() {
      // Leaving a finished number slides it away.
      if (!_numberFocus.hasFocus && _numberDone) _editing = false;
    });
    _syncSlide();
  }

  /// Backspace in an empty field goes to the field before.
  KeyEventResult _stepBack(KeyEvent e, TextEditingController c, VoidCallback back) {
    if (e is! KeyDownEvent || e.logicalKey != LogicalKeyboardKey.backspace || c.text.isNotEmpty) {
      return KeyEventResult.ignored;
    }
    back();
    return KeyEventResult.handled;
  }

  void _syncSlide() {
    if (_collapsed == _wasCollapsed) return;
    _wasCollapsed = _collapsed;
    final to = _collapsed ? 1.0 : 0.0;
    if (MediaQuery.disableAnimationsOf(context)) {
      _slide.value = to;
    } else {
      _slide.animateWith(SpringSimulation(_spring, _slide.value, to, _slide.velocity, snapToEnd: true));
    }
  }

  /// Waits for the field to be on screen before focusing it.
  void _focusNext(FocusNode f) => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted) f.requestFocus();
  });

  void _editNumber() {
    setState(() => _editing = true);
    _syncSlide();
    _number.selection = TextSelection.collapsed(offset: _number.text.length);
    _focusNext(_numberFocus);
  }

  void _onNumber() {
    final complete = _digits.length == _brand.length;
    final bad = complete && !validCardNumber(_digits);
    setState(() {
      _numberError = bad;
      if (complete && !bad) _editing = false;
    });
    if (bad) {
      HapticFeedback.heavyImpact();
      if (!MediaQuery.disableAnimationsOf(context)) _shake.forward(from: 0);
    } else if (complete) {
      _syncSlide();
      _focusNext(_expiryFocus);
    }
  }

  void _onExpiry() {
    setState(() {});
    if (_exp.length == 4 && _expError == null) _dayFocus.requestFocus();
  }

  /// Types an example card like a person would. Good for demos: no real card needed.
  void _fillExample() {
    _typing?.cancel();
    final year = ((DateTime.now().year + 3) % 100).toString().padLeft(2, '0');
    const number = '4242424242424242';
    _number.clear();
    _expiry.clear();
    _day.clear();
    setState(() {
      _editing = true;
      _numberError = false;
    });
    _syncSlide();
    final steps = <VoidCallback>[
      for (var i = 1; i <= number.length; i++)
        () {
          _number.text = CardBrand.visa.split(number.substring(0, i)).join(' ');
          _onNumber();
        },
      for (final e in ['1', '12 / ', '12 / ${year[0]}', '12 / $year'])
        () {
          _expiry.text = e;
          _onExpiry();
        },
      for (final d in ['1', '10']) () => setState(() => _day.text = d),
    ];
    void run(int i) {
      if (!mounted || i >= steps.length) return;
      steps[i]();
      _typing = Timer(Duration(milliseconds: i == number.length - 1 ? 260 : 45), () => run(i + 1));
    }

    run(0);
  }

  Future<void> _confirm() async {
    if (!_ready || _status != _Status.idle) return;
    FocusScope.of(context).unfocus();
    setState(() => _status = _Status.saving);
    final d = _digits;
    final card = CardDetails(
      _brand,
      d.substring(d.length - 4),
      '${_exp.substring(0, 2)}/${_exp.substring(2)}',
      _dayValue,
    );
    final results = await Future.wait<Object?>([
      widget.onConfirm(card).catchError((Object _) => false),
      Future<void>.delayed(const Duration(milliseconds: 1100)),
    ]);
    if (!mounted) return;
    if (results.first != true) return setState(() => _status = _Status.idle);
    HapticFeedback.mediumImpact();
    setState(() => _status = _Status.saved);
    await Future<void>.delayed(const Duration(milliseconds: 1400));
    if (mounted) widget.onDone();
  }

  TextStyle get _style => TextStyle(
    fontSize: 15,
    letterSpacing: 0.4,
    color: C.ink,
    fontFeatures: const [FontFeature.tabularFigures()],
  );

  /// How far the number slides so only its last group shows.
  double _shiftFor(BuildContext context) {
    final groups = _brand.split(_digits);
    if (groups.length < 2) return 0;
    final p = TextPainter(
      text: TextSpan(
        text: '${groups.take(groups.length - 1).join(' ')} ',
        style: DefaultTextStyle.of(context).style.merge(_style),
      ),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final w = p.width;
    p.dispose();
    return w;
  }

  @override
  Widget build(BuildContext context) {
    final error = _numberError ? 'Esse número de cartão não parece certo' : _expError;
    final focused = _numberFocus.hasFocus || _expiryFocus.hasFocus || _dayFocus.hasFocus;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: Text('Cartão', style: T.body)),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _status == _Status.idle ? _fillExample : null,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  'Usar cartão de exemplo',
                  style: T.small.copyWith(decoration: TextDecoration.underline),
                ),
              ),
            ),
          ],
        ),
        AnimatedBuilder(
          animation: _shake,
          builder: (_, child) => Transform.translate(offset: Offset(_shakeX(_shake.value), 0), child: child),
          child: IgnorePointer(
            ignoring: _status != _Status.idle,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              height: 52,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(
                color: C.bg,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: error != null ? C.accent : (focused ? C.muted : C.track), width: 1.2),
              ),
              child: Row(
                children: [
                  _brandSlot(),
                  const SizedBox(width: 12),
                  Expanded(child: _numberBox(context)),
                  _rest(),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        _hint(error),
        const SizedBox(height: 14),
        _button(),
      ],
    );
  }

  static final _shakeSteps = TweenSequence<double>([
    for (final (a, b) in [(0.0, -8.0), (-8.0, 7.0), (7.0, -4.0), (-4.0, 2.0), (2.0, 0.0)])
      TweenSequenceItem(tween: Tween(begin: a, end: b), weight: 1),
  ]);

  static double _shakeX(double t) => _shakeSteps.transform(Curves.easeOut.transform(t));

  static Widget _rise(Widget child, Animation<double> a) => FadeTransition(
    opacity: a,
    child: AnimatedBuilder(
      animation: a,
      builder: (_, c) => Transform.translate(offset: Offset(0, 6 * (1 - a.value)), child: c),
      child: child,
    ),
  );

  Widget _brandSlot() => SizedBox(
    width: 32,
    height: 22,
    child: AnimatedSwitcher(
      duration: _fade,
      switchInCurve: _ease,
      transitionBuilder: _rise,
      child: _dayFocus.hasFocus
          ? Icon(Icons.event_rounded, key: const ValueKey('day'), size: 22, color: C.muted)
          : Semantics(key: ValueKey(_brand), label: _brand.label, child: BrandMark(_brand)),
    ),
  );

  /// The number is drawn under a see-through field, so its groups can fade and slide.
  Widget _numberBox(BuildContext context) {
    final shift = _shiftFor(context);
    return ClipRect(
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (_digits.isEmpty && !_numberFocus.hasFocus)
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'Número do cartão',
                style: TextStyle(fontSize: 15, color: C.faint),
                maxLines: 1,
              ),
            )
          else
            AnimatedBuilder(
              animation: _slide,
              builder: (_, _) => OverflowBox(
                alignment: Alignment.centerLeft,
                minWidth: 0,
                minHeight: 0,
                maxWidth: double.infinity,
                child: Transform.translate(
                  offset: Offset(-shift * _slide.value, 0),
                  child: Text.rich(_numberSpan(1 - _slide.value), maxLines: 1, softWrap: false),
                ),
              ),
            ),
          if (_collapsed)
            Semantics(
              button: true,
              label: 'Editar número do cartão final ${_digits.substring(_digits.length - 4)}',
              child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: _editNumber),
            )
          else
            Align(
              alignment: Alignment.centerLeft,
              child: TextField(
                key: const ValueKey('card-number'),
                controller: _number,
                focusNode: _numberFocus,
                keyboardType: TextInputType.number,
                autocorrect: false,
                enableSuggestions: false,
                cursorColor: C.ink,
                style: _style.copyWith(color: Colors.transparent),
                decoration: const InputDecoration.collapsed(hintText: ''),
                inputFormatters: [_NumberFormatter()],
                onChanged: (_) => _onNumber(),
              ),
            ),
        ],
      ),
    );
  }

  /// Typed digits plus the ghost digits still to type. [others] = how visible the first groups are.
  TextSpan _numberSpan(double others) {
    final groups = _brand.split(_digits), sizes = _brand.groups;
    final spans = <TextSpan>[];
    for (var i = 0; i < sizes.length; i++) {
      final typed = i < groups.length ? groups[i] : '', last = i == sizes.length - 1;
      spans.add(
        TextSpan(
          text: typed,
          style: TextStyle(color: C.ink.withValues(alpha: last ? 1 : others.clamp(0.0, 1.0))),
        ),
      );
      spans.add(
        TextSpan(
          text: '${'0' * (sizes[i] - typed.length)}${last ? '' : ' '}',
          style: TextStyle(color: C.track),
        ),
      );
    }
    return TextSpan(style: _style, children: spans);
  }

  Widget _rest() => AnimatedSwitcher(
    duration: const Duration(milliseconds: 450),
    reverseDuration: const Duration(milliseconds: 120),
    switchInCurve: _ease,
    transitionBuilder: (child, a) => FadeTransition(
      opacity: a,
      child: AnimatedBuilder(
        animation: a,
        builder: (_, c) => Transform.translate(offset: Offset(16 * (1 - a.value), 0), child: c),
        child: child,
      ),
    ),
    child: !_collapsed
        ? const SizedBox.shrink()
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _small('card-expiry', _expiry, _expiryFocus, 'MM / AA', 78, _ExpiryFormatter(), _onExpiry, _expError != null),
              const SizedBox(width: 10),
              _small('card-day', _day, _dayFocus, 'Fecha', 50, _DayFormatter(), () => setState(() {}), _badDay),
            ],
          ),
  );

  Widget _small(
    String key,
    TextEditingController c,
    FocusNode f,
    String hint,
    double width,
    TextInputFormatter format,
    VoidCallback onChanged,
    bool bad,
  ) => SizedBox(
    width: width,
    child: TextField(
      key: ValueKey(key),
      controller: c,
      focusNode: f,
      keyboardType: TextInputType.number,
      cursorColor: C.ink,
      style: _style.copyWith(letterSpacing: 0, color: bad ? C.accent : C.ink),
      decoration: InputDecoration.collapsed(
        hintText: hint,
        hintStyle: TextStyle(fontSize: 15, color: C.faint),
      ),
      inputFormatters: [format],
      onChanged: (_) => onChanged(),
    ),
  );

  Widget _hint(String? error) {
    final bad = error != null || _badDay;
    final onDay = _dayFocus.hasFocus || _badDay;
    final text =
        error ?? (onDay ? 'Dia em que a fatura fecha (1 a 28)' : 'Só os 4 últimos números ficam salvos');
    return SizedBox(
      height: 18,
      child: AnimatedSwitcher(
        duration: _fade,
        switchInCurve: _ease,
        transitionBuilder: _rise,
        layoutBuilder: (cur, prev) => Stack(alignment: Alignment.centerLeft, children: [...prev, ?cur]),
        child: Row(
          key: ValueKey('$text$bad'),
          children: [
            if (!bad && !onDay) ...[
              Icon(Icons.lock_outline_rounded, size: 13, color: C.muted),
              const SizedBox(width: 5),
            ],
            Expanded(
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: T.small.copyWith(color: bad ? C.accent : C.muted),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _button() {
    final on = _ready || _status != _Status.idle;
    final fg = _status == _Status.saved ? Colors.white : (on ? C.onInk : C.faint);
    final label = TextStyle(color: fg, fontWeight: FontWeight.w600);
    return Semantics(
      button: true,
      enabled: on,
      liveRegion: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _confirm,
        child: AnimatedContainer(
          duration: _fade,
          curve: Curves.easeOut,
          height: 52,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: _status == _Status.saved ? C.green : (on ? C.ink : C.track),
            borderRadius: BorderRadius.circular(26),
          ),
          child: AnimatedSwitcher(
            duration: _fade,
            switchInCurve: _ease,
            transitionBuilder: _rise,
            child: Row(
              key: ValueKey(_status),
              mainAxisSize: MainAxisSize.min,
              children: switch (_status) {
                _Status.idle => [Text('Confirmar', style: label)],
                _Status.saving => [
                  SizedBox.square(dimension: 15, child: CircularProgressIndicator(strokeWidth: 2, color: fg)),
                  const SizedBox(width: 9),
                  Text('Salvando', style: label),
                ],
                _Status.saved => [
                  Icon(Icons.check_rounded, size: 18, color: fg),
                  const SizedBox(width: 7),
                  Text('Cartão adicionado', style: label),
                ],
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// Adds the spaces of the brand and keeps the cursor next to the digit it was after.
class _NumberFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue old, TextEditingValue now) {
    final caret = now.selection.end.clamp(0, now.text.length);
    var digits = _CardFieldState._only(now.text);
    final brand = CardBrand.of(digits);
    if (digits.length > brand.length) digits = digits.substring(0, brand.length);
    final before = min(_CardFieldState._only(now.text.substring(0, caret)).length, digits.length);
    final text = brand.split(digits).join(' ');
    var at = 0, seen = 0;
    while (at < text.length && seen < before) {
      if (text[at] != ' ') seen++;
      at++;
    }
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: at),
    );
  }
}

/// "4" becomes "04 / ", "1229" becomes "12 / 29".
class _ExpiryFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue old, TextEditingValue now) {
    var d = _CardFieldState._only(now.text);
    if (d.length > 4) d = d.substring(0, 4);
    final deleting = now.text.length < old.text.length;
    // Deleting the " / " takes a month digit with it.
    if (deleting && d.length == 2 && _CardFieldState._only(old.text).length == 2) d = d.substring(0, 1);
    if (!deleting && d.length == 1 && int.parse(d) > 1) d = '0$d';
    final text = d.length < 2 ? d : '${d.substring(0, 2)} / ${d.substring(2)}';
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}

class _DayFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue old, TextEditingValue now) {
    var d = _CardFieldState._only(now.text);
    if (d.length > 2) d = d.substring(0, 2);
    return TextEditingValue(
      text: d,
      selection: TextSelection.collapsed(offset: d.length),
    );
  }
}
