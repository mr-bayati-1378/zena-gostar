/// انتخاب طرف حساب و کالا از فهرست، با جست‌وجو و ساختن فوری مورد تازه.
library;

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../ledger/ledger.dart';
import 'common.dart';
import 'item_form.dart';
import 'theme.dart';
import 'widgets.dart';

/// فرم کوتاه طرف حساب: فقط اسم لازم است.
class PartyForm extends StatefulWidget {
  const PartyForm({super.key, this.partyId, this.initialName});
  final String? partyId;
  final String? initialName;

  @override
  State<PartyForm> createState() => _PartyFormState();
}

class _PartyFormState extends State<PartyForm> {
  late final _name = TextEditingController(text: widget.initialName);
  final _phone = TextEditingController();
  final _limit = TextEditingController();
  String? _error;
  bool _loaded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loaded || widget.partyId == null) return;
    _loaded = true;
    final app = AppScope.of(context);
    final p = app.ledger.party(widget.partyId!);
    _name.text = p.name;
    _phone.text = p.phone ?? '';
    _limit.text =
        p.creditLimit?.format(unit: app.profile!.unit, withUnit: false) ?? '';
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _limit.dispose();
    super.dispose();
  }

  void _save() {
    final app = AppScope.of(context);
    try {
      final limit = readMoney(_limit.text, app.profile!.unit, 'سقف نسیه');
      final String id;
      if (widget.partyId == null) {
        id = app.ledger.addParty(
          name: _name.text,
          phone: _phone.text,
          creditLimit: limit,
        );
      } else {
        id = widget.partyId!;
        app.ledger.updateParty(
          id,
          name: _name.text,
          phone: _phone.text,
          creditLimit: limit,
        );
      }
      app.ledgerChanged();
      Navigator.of(context).pop(id);
    } on FormatException catch (e) {
      setState(() => _error = e.message);
    } on LedgerException catch (e) {
      setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final unit = AppScope.of(context).profile!.unit;
    return Scaffold(
      appBar: PageBar(
        title: Text(
          widget.partyId == null ? 'طرف حساب تازه' : 'ویرایش طرف حساب',
          style: T.bodyStrong,
        ),
      ),
      body: PageColumn(
        children: [
          const SizedBox(height: 12),
          Group(
            footer: 'مشتری، فروشنده، یا هر کسی که با او حساب و کتاب داری.',
            children: [
              FieldRow(
                label: 'اسم',
                controller: _name,
                hint: 'مثلاً آقای رضایی',
                autofocus: widget.partyId == null,
                onChanged: (_) => setState(() => _error = null),
              ),
              FieldRow(
                label: 'موبایل',
                controller: _phone,
                hint: 'اختیاری',
                ltr: true,
                keyboardType: TextInputType.phone,
                maxLength: 15,
              ),
            ],
          ),
          Group(
            header: 'سقف نسیه',
            footer: 'اگر بدهی‌اش از این بیشتر شود، هنگام فروش هشدار می‌دهیم.',
            children: [
              FieldRow(
                label: 'حداکثر',
                controller: _limit,
                hint: 'اختیاری',
                suffix: unit.label,
                keyboardType: TextInputType.number,
                onChanged: (_) => setState(() => _error = null),
              ),
            ],
          ),
          if (_error != null) ErrorNote(_error!),
        ],
      ),
      bottomNavigationBar: BottomAction(
        child: PrimaryButton(
          label: 'ذخیره',
          onPressed: _name.text.trim().isEmpty ? null : _save,
        ),
      ),
    );
  }
}

/// انتخاب طرف حساب. برمی‌گرداند: شناسه طرف حساب.
class PartyPicker extends StatefulWidget {
  const PartyPicker({super.key, this.title = 'طرف حساب', this.initialQuery});
  final String title;

  /// اسمی که از قبل در جست‌وجو نوشته می‌شود (مثلاً اسمی که دستیار شنیده).
  final String? initialQuery;

  @override
  State<PartyPicker> createState() => _PartyPickerState();
}

class _PartyPickerState extends State<PartyPicker> {
  late final _search = TextEditingController(text: widget.initialQuery);

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    final id = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => PartyForm(initialName: _search.text.trim()),
      ),
    );
    if (id != null && mounted) Navigator.of(context).pop(id);
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final unit = app.profile!.unit;
    final balances = app.ledger.partyBalances();
    final list = app.ledger.parties(query: _search.text);
    return Scaffold(
      appBar: PageBar(title: Text(widget.title, style: T.bodyStrong)),
      body: PageColumn(
        children: [
          const SizedBox(height: 12),
          SearchBox(
            controller: _search,
            hint: 'جست‌وجوی اسم یا موبایل',
            onChanged: () => setState(() {}),
          ),
          Group(
            children: [
              ListRow(
                title: _search.text.trim().isEmpty
                    ? 'طرف حساب تازه'
                    : 'ساختن «${_search.text.trim()}»',
                titleStyle: T.body.copyWith(color: C.tint),
                leading: const IconBadge(LucideIcons.userPlus, C.tint),
                onTap: _create,
                showChevron: false,
              ),
              for (final p in list)
                ListRow(
                  title: p.name,
                  subtitle: balances[p.id] == null
                      ? p.phone
                      : owesText(balances[p.id]!, unit),
                  onTap: () => Navigator.of(context).pop(p.id),
                  showChevron: false,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// انتخاب کالا (یا خدمت). برمی‌گرداند: شناسه کالا.
class ItemPicker extends StatefulWidget {
  const ItemPicker({super.key, this.kind});
  final ItemKind? kind;

  @override
  State<ItemPicker> createState() => _ItemPickerState();
}

class _ItemPickerState extends State<ItemPicker> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    final id = await Navigator.of(context)
        .push<String>(MaterialPageRoute(builder: (_) => const ItemForm()));
    if (id != null && mounted) Navigator.of(context).pop(id);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppScope.of(context).ledger;
    final levels = {for (final r in l.stockList()) r.itemId: r.level.qty};
    final list = l.items(query: _search.text, kind: widget.kind);
    return Scaffold(
      appBar: PageBar(title: Text('کدام کالا؟', style: T.bodyStrong)),
      body: PageColumn(
        children: [
          const SizedBox(height: 12),
          SearchBox(
            controller: _search,
            hint: 'جست‌وجوی کالا',
            onChanged: () => setState(() {}),
          ),
          Group(
            children: [
              ListRow(
                title: 'کالای تازه',
                titleStyle: T.body.copyWith(color: C.tint),
                leading: const IconBadge(LucideIcons.packagePlus, C.tint),
                onTap: _create,
                showChevron: false,
              ),
              for (final i in list)
                ListRow(
                  title: i.name,
                  subtitle: levels[i.id] == null
                      ? null
                      : 'موجودی ${levels[i.id]!.format()} ${i.unit}',
                  onTap: () => Navigator.of(context).pop(i.id),
                  showChevron: false,
                ),
            ],
          ),
        ],
      ),
    );
  }
}
