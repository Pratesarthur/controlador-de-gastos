import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'card_field.dart';
import 'card_folder.dart';
import 'save_button.dart';
import 'store.dart';
import 'theme.dart';
import 'widgets.dart';

/// Contas e cartões: list, choose the favorite (shown on Início) and add new ones.
enum AccountsMode { both, accounts, cards }

class AccountsScreen extends StatelessWidget {
  final AccountsMode mode;
  const AccountsScreen({super.key, this.mode = AccountsMode.both});

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: ListenableBuilder(
            listenable: Store.i,
            builder: (context, _) {
              final s = Store.i;
              return ListView(
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 40),
                children: [
                  Row(children: [
                    RoundIcon(Icons.arrow_back_rounded, onTap: () => Navigator.of(context).pop()),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        switch (mode) {
                          AccountsMode.accounts => 'Minhas contas',
                          AccountsMode.cards => 'Meus cartões',
                          _ => 'Contas e cartões',
                        },
                        style: T.title,
                      ),
                    ),
                  ]),
                  const SizedBox(height: 18),
                  if (mode != AccountsMode.cards) ...[
                  _Header('Contas', 'Nova conta', () => _newAccount(context)),
                  for (final a in s.accounts)
                    _Row(
                      icon: Icons.account_balance_outlined,
                      title: a.name,
                      sub: 'Saldo ${brl(s.accountBalance(a))}',
                      fav: a.id == s.favAccountId,
                      onFav: () => s.setFavoriteAccount(a.id),
                    ),
                  ],
                  if (mode == AccountsMode.both) const SizedBox(height: 18),
                  if (mode != AccountsMode.accounts) ...[
                  _Header('Cartões de crédito', 'Novo cartão', () => _newCard(context)),
                  if (s.cards.isEmpty) Padding(padding: EdgeInsets.all(16), child: Text('Nenhum cartão cadastrado', style: T.sub)),
                  for (final (i, c) in s.cards.indexed)
                    Padding(
                      key: ValueKey(c.id),
                      padding: const EdgeInsets.only(top: 6, bottom: 18),
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 420),
                          child: CardFolder(
                            card: c,
                            spent: s.cycleOf(c).spent,
                            favorite: c.id == s.favCardId,
                            color: _cardColors[i % _cardColors.length],
                            onFavorite: () => s.setFavoriteCard(c.id),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              );
            },
          ),
        ),
      );

  void _newAccount(BuildContext context) => _form(context, 'Nova conta', [
        _Field('name', 'Nome da conta', text: true),
        _Field('value', 'Saldo atual (R\$)'),
      ], (v) {
        final name = v['name']!.trim();
        return name.isEmpty ? null : () => Store.i.addAccount(name, _num(v['value']!));
      });

  void _newCard(BuildContext context) => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: Colors.transparent,
        builder: (_) => const _NewCard(),
      );
}

const _cardColors = [Color(0xFF232326), Color(0xFF2557D6), Color(0xFF0F7A3D), Color(0xFF6D3FC8), Color(0xFFB8430F)];

double _num(String s) => double.tryParse(s.trim().replaceAll('.', '').replaceAll(',', '.')) ?? 0;

class _Field {
  final String key, label;
  final bool text;
  const _Field(this.key, this.label, {this.text = false});
}

/// [save] returns what saves the values, or null when they are not valid.
void _form(
  BuildContext context,
  String title,
  List<_Field> fields,
  Future<bool> Function()? Function(Map<String, String>) save,
) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _Form(title, fields, save),
    );

class _Form extends StatefulWidget {
  final String title;
  final List<_Field> fields;
  final Future<bool> Function()? Function(Map<String, String>) save;
  const _Form(this.title, this.fields, this.save);
  @override
  State<_Form> createState() => _FormState();
}

class _FormState extends State<_Form> {
  late final _ctrls = {for (final f in widget.fields) f.key: TextEditingController()};
  bool _error = false;

  @override
  void dispose() {
    for (final c in _ctrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<bool> Function()? get _action => widget.save({for (final e in _ctrls.entries) e.key: e.value.text});

  bool _validate() {
    final ok = _action != null;
    setState(() => _error = !ok);
    return ok;
  }

  @override
  Widget build(BuildContext context) => _Sheet(
        title: widget.title,
        children: [
          for (final f in widget.fields) _FieldBox(f, _ctrls[f.key]!),
          if (_error)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text('Confira os campos acima', style: T.small.copyWith(color: C.accent, fontWeight: FontWeight.w600)),
            ),
          const SizedBox(height: 4),
          SaveButton(
            validate: _validate,
            onSave: () async => await _action?.call() ?? false,
            onDone: () => Navigator.of(context).pop(),
          ),
        ],
      );
}

/// New card: name and limit, then the animated card field.
class _NewCard extends StatefulWidget {
  const _NewCard();
  @override
  State<_NewCard> createState() => _NewCardState();
}

class _NewCardState extends State<_NewCard> {
  final _name = TextEditingController(), _limit = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    _limit.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _Sheet(
        title: 'Novo cartão',
        children: [
          _FieldBox(const _Field('name', 'Nome do cartão', text: true), _name),
          _FieldBox(const _Field('value', 'Limite (R\$)'), _limit),
          ValueListenableBuilder(
            valueListenable: _name,
            builder: (context, name, _) => CardField(
              formReady: name.text.trim().isNotEmpty,
              onConfirm: (c) => Store.i.addCard(
                _name.text.trim(),
                c.closingDay,
                _num(_limit.text),
                brand: c.brand.name,
                last4: c.last4,
                expiry: c.expiry,
              ),
              onDone: () => Navigator.of(context).pop(),
            ),
          ),
        ],
      );
}

class _Sheet extends StatelessWidget {
  final String title;
  final List<Widget> children;
  const _Sheet({required this.title, required this.children});
  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: Container(
          margin: const EdgeInsets.all(8),
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(color: C.surface, borderRadius: BorderRadius.circular(30)),
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(title, style: T.title.copyWith(fontSize: 20)),
              const SizedBox(height: 14),
              ...children,
            ]),
          ),
        ),
      );
}

class _FieldBox extends StatelessWidget {
  final _Field field;
  final TextEditingController controller;
  const _FieldBox(this.field, this.controller);
  @override
  Widget build(BuildContext context) => Container(
        height: 46,
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(color: C.bg, borderRadius: BorderRadius.circular(13)),
        child: TextField(
          controller: controller,
          keyboardType: field.text ? TextInputType.text : const TextInputType.numberWithOptions(decimal: true),
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: C.ink),
          decoration: InputDecoration(
              border: InputBorder.none,
              hintText: field.label,
              hintStyle: TextStyle(color: C.faint, fontWeight: FontWeight.w400)),
        ),
      );
}

class _Header extends StatelessWidget {
  final String title, action;
  final VoidCallback onTap;
  const _Header(this.title, this.action, this.onTap);
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(children: [
          Expanded(child: Text(title, style: T.body)),
          GestureDetector(
            onTap: onTap,
            child: Text('+ $action', style: T.small.copyWith(color: C.accent, fontWeight: FontWeight.w600)),
          ),
        ]),
      );
}

class _Row extends StatelessWidget {
  final IconData icon;
  final String title, sub;
  final bool fav;
  final VoidCallback onFav;
  const _Row({required this.icon, required this.title, required this.sub, required this.fav, required this.onFav});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: SoftCard(
          padding: const EdgeInsets.all(12),
          child: Row(children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(color: C.bg, borderRadius: BorderRadius.circular(12)),
              child: Icon(icon, size: 18, color: C.ink),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: T.body.copyWith(fontSize: 13)),
                Text(sub, style: T.small),
              ]),
            ),
            Pressable(
              onTap: () {
                HapticFeedback.selectionClick();
                onFav();
              },
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: AnimatedSwitcher(
                  duration: Motion.fast,
                  transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
                  child: Icon(fav ? Icons.star_rounded : Icons.star_border_rounded,
                      key: ValueKey(fav), size: 24, color: fav ? C.accent : C.faint),
                ),
              ),
            ),
          ]),
        ),
      );
}
