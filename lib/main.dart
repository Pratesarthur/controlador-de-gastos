import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'add_sheet.dart';
import 'analytics_screen.dart';
import 'overview_screen.dart';
import 'reports_screen.dart';
import 'settings_screen.dart';
import 'store.dart';
import 'theme.dart';
import 'widgets.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  Store.i.start(); // opens the SQLite database; the app shows a spinner meanwhile
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.dark,
    statusBarBrightness: Brightness.light,
  ));
  runApp(const FinanceApp());
}

class FinanceApp extends StatelessWidget {
  const FinanceApp({super.key});
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
        valueListenable: darkNotifier,
        builder: (context, dark, _) {
          C.dark = dark;
          // Colours are read from [C] directly, so a theme switch rebuilds the whole tree.
          return MaterialApp(
            debugShowCheckedModeBanner: false,
            title: 'inFinance',
            locale: const Locale('pt', 'BR'),
            supportedLocales: const [Locale('pt', 'BR')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            theme: buildTheme(),
            builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
              value: SystemUiOverlayStyle(
                statusBarColor: Colors.transparent,
                statusBarIconBrightness: dark ? Brightness.light : Brightness.dark,
                statusBarBrightness: dark ? Brightness.dark : Brightness.light,
              ),
              child: child!,
            ),
            home: KeyedSubtree(
              key: ValueKey(dark),
              child: ListenableBuilder(
                listenable: Store.i,
                builder: (context, _) {
                  final s = Store.i;
                  if (!s.authKnown) return const _Splash();
                  if (s.loading || s.loadError != null) return _Splash(error: s.loadError);
                  if (s.user == null && !s.offline) return const AuthScreen();
                  return const Shell();
                },
              ),
            ),
          );
        },
      );
}

/// Shown while the database opens and the user's data is read, or when that failed.
class _Splash extends StatelessWidget {
  final String? error;
  const _Splash({this.error});
  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: error == null
                ? CircularProgressIndicator(color: C.accent)
                : Column(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.error_outline_rounded, size: 40, color: C.faint),
                    const SizedBox(height: 12),
                    Text(error!, textAlign: TextAlign.center, style: T.sub),
                    const SizedBox(height: 16),
                    TextButton(onPressed: Store.i.signOut, child: const Text('Sair')),
                  ]),
          ),
        ),
      );
}

/// Remembered across theme switches (which rebuild the tree).
int _lastTab = 0;

class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int _tab = _lastTab;
  bool _adding = false;

  static const items = [
    (Icons.home_rounded, 'Início'),
    (Icons.insights_rounded, 'Análises'),
    (Icons.receipt_long_rounded, 'Transações'),
    (Icons.settings_rounded, 'Ajustes'),
  ];

  Widget _screen() => switch (_tab) {
        0 => const HomeScreen(),
        1 => const AnalyticsScreen(),
        2 => const ReportsScreen(),
        _ => const SettingsScreen(),
      };

  Future<void> _add() async {
    HapticFeedback.mediumImpact();
    setState(() => _adding = true);
    await showAddSheet(context);
    if (mounted) setState(() => _adding = false);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Stack(children: [
          SafeArea(
            bottom: false,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 280),
              switchInCurve: Motion.curve,
              transitionBuilder: (child, a) => FadeTransition(
                opacity: a,
                child: SlideTransition(
                    position: Tween(begin: const Offset(0, 0.02), end: Offset.zero).animate(a), child: child),
              ),
              child: KeyedSubtree(key: ValueKey(_tab), child: _screen()),
            ),
          ),
          Positioned(
            left: 16,
            right: 16,
            bottom: 0,
            child: SafeArea(
              top: false,
              child: _NavBar(
                index: _tab,
                adding: _adding,
                onTap: (i) {
                  HapticFeedback.selectionClick();
                  setState(() => _tab = _lastTab = i);
                },
                onAdd: _add,
              ),
            ),
          ),
        ]),
      );
}

class _NavBar extends StatelessWidget {
  final int index;
  final bool adding;
  final ValueChanged<int> onTap;
  final VoidCallback onAdd;
  const _NavBar({required this.index, required this.adding, required this.onTap, required this.onAdd});

  Widget _item(int i) {
    final sel = i == index;
    return Expanded(
      child: Pressable(
        onTap: () => onTap(i),
        child: SizedBox(
          height: 60,
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            AnimatedScale(
              scale: sel ? 1.12 : 1,
              duration: Motion.base,
              curve: Motion.spring,
              child: Icon(_ShellState.items[i].$1, size: 22, color: sel ? C.ink : C.faint),
            ),
            const SizedBox(height: 3),
            AnimatedDefaultTextStyle(
              duration: Motion.fast,
              style: TextStyle(fontSize: 10.5, fontWeight: sel ? FontWeight.w700 : FontWeight.w500, color: sel ? C.ink : C.faint),
              child: Text(_ShellState.items[i].$2),
            ),
            const SizedBox(height: 3),
            AnimatedContainer(
              duration: Motion.base,
              curve: Motion.curve,
              width: sel ? 14 : 0,
              height: 3,
              decoration: BoxDecoration(color: C.accent, borderRadius: BorderRadius.circular(2)),
            ),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: 12),
        child: Stack(clipBehavior: Clip.none, alignment: Alignment.topCenter, children: [
          Container(
            margin: const EdgeInsets.only(top: 22), // keeps the + button inside the hit-test area
            padding: const EdgeInsets.symmetric(horizontal: 6),
            decoration: BoxDecoration(
              color: C.surface,
              borderRadius: BorderRadius.circular(28),
              boxShadow: const [BoxShadow(color: Color(0x1A000000), blurRadius: 24, offset: Offset(0, 8))],
            ),
            child: Row(children: [
              _item(0),
              _item(1),
              const SizedBox(width: 76), // room for the + button
              _item(2),
              _item(3),
            ]),
          ),
          Positioned(
            top: 0,
            child: Pressable(
              onTap: onAdd,
              child: Container(
                width: 62,
                height: 62,
                decoration: BoxDecoration(
                  color: C.ink,
                  shape: BoxShape.circle,
                  border: Border.all(color: C.bg, width: 5),
                  boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 16, offset: Offset(0, 6))],
                ),
                child: AnimatedRotation(
                  turns: adding ? 0.125 : 0,
                  duration: Motion.base,
                  curve: Motion.spring,
                  child: Icon(Icons.add_rounded, color: C.onInk, size: 30),
                ),
              ),
            ),
          ),
        ]),
      );
}
