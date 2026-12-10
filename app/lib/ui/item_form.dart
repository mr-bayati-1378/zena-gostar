/// تعریف یا ویرایش کالا. فقط چیزهایی پرسیده می‌شود که این کسب‌وکار لازم دارد.
library;

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../core/business.dart';
import '../core/money.dart';
import '../core/quantity.dart';
import '../ledger/drafts.dart';
import '../ledger/ledger.dart';
import 'theme.dart';
import 'widgets.dart';

/// واحدهای رایج؛ کاربر می‌تواند واحد دلخواه هم بنویسد.
const commonUnits = [
  'عدد',
  'کیلو',
  'گرم',
  'متر',
  'لیتر',
  'بسته',
  'کارتن',
  'جفت',
  'دست',
];

class ItemForm extends StatefulWidget {
  const ItemForm({super.key, this.itemId});

  /// خالی = کالای تازه.
  final String? itemId;

  @override
  State<ItemForm> createState() => _ItemFormState();
}

class _ItemFormState extends State<ItemForm> {
  final _name = TextEditingController();
  final _sale = TextEditingController();
  final _buy = TextEditingController();
  final _barcode = TextEditingController();
  final _min = TextEditingController();
  final _openQty = TextEditingController();
  final _openCost = TextEditingController();
  String _unit = commonUnits.first;
  String? _error;
  bool _loaded = false;

  bool get _isNew => widget.itemId == null;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loaded || _isNew) return;
    _loaded = true;
    final app = AppScope.of(context);
    final it = app.ledger.item(widget.itemId!);
    final unit = app.profile!.unit;
    _name.text = it.name;
    _unit = it.unit;
    _sale.text = it.salePrice?.format(unit: unit, withUnit: false) ?? '';
    _buy.text = it.purchasePrice?.format(unit: unit, withUnit: false) ?? '';
    _barcode.text = it.barcode ?? '';
    _min.text = it.minStock?.format() ?? '';
  }

  @override
  void dispose() {
    for (final c in [_name, _sale, _buy, _barcode, _min, _openQty, _openCost]) {
      c.dispose();
    }
    super.dispose();
  }

  /// متن خالی = null؛ متن نامعتبر = خطا.
  Money? _money(TextEditingController c, MoneyUnit unit, String field) {
    if (c.text.trim().isEmpty) return null;
    final m = Money.tryParse(c.text, unit: unit);
    if (m == null || m.isNegative) {
      throw FormatException('$field را درست بنویس؛ فقط عدد.');
    }
    try {
      m.rialInt;
    } on ArgumentError {
      throw FormatException('$field کسری از ریال دارد.');
    }
    return m;
  }

  Qty? _qty(TextEditingController c, String field) {
    if (c.text.trim().isEmpty) return null;
    final q = Qty.tryParse(c.text);
    if (q == null || q.isNegative) {
      throw FormatException('$field را درست بنویس؛ تا سه رقم اعشار.');
    }
    return q;
  }

  void _save() {
    final app = AppScope.of(context);
    final unit = app.profile!.unit;
    try {
      final sale = _money(_sale, unit, 'قیمت فروش');
      final buy = _money(_buy, unit, 'قیمت خرید');
      final min = _qty(_min, 'حداقل موجودی');
      final openQty = _qty(_openQty, 'موجودی الان');
      final openCost = _money(_openCost, unit, 'قیمت خرید هر واحد') ?? buy;
      final l = app.ledger;
      if (_isNew) {
        final id = l.addItem(
          name: _name.text,
          unit: _unit,
          salePrice: sale,
          purchasePrice: buy,
          barcode: _barcode.text,
          minStock: min,
        );
        if (openQty != null && openQty.isPositive) {
          l.post(
            OpeningStockDraft(
              lines: [
                CostLine(
                  itemId: id,
                  qty: openQty,
                  unitCost: openCost ?? Money.zero,
                ),
              ],
              note: 'موجودی هنگام تعریف کالا',
            ),
          );
        }
        app.ledgerChanged();
        Navigator.of(context).pop(id);
      } else {
        l.updateItem(
          widget.itemId!,
          name: _name.text,
          unit: _unit,
          salePrice: sale,
          purchasePrice: buy,
          barcode: _barcode.text,
          minStock: min,
        );
        app.ledgerChanged();
        Navigator.of(context).pop(widget.itemId);
      }
    } on FormatException catch (e) {
      setState(() => _error = e.message);
    } on LedgerException catch (e) {
      setState(() => _error = e.message);
    }
  }

  Future<void> _pickUnit() async {
    final picked = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => _UnitPicker(current: _unit)),
    );
    if (picked != null) setState(() => _unit = picked);
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final profile = app.profile!;
    final money = profile.unit.label;

    return Scaffold(
      appBar: PageBar(
        title: Text(_isNew ? 'کالای تازه' : 'ویرایش کالا', style: T.bodyStrong),
      ),
      body: PageColumn(
        children: [
          const SizedBox(height: 12),
          Group(
            children: [
              FieldRow(
                label: 'اسم',
                controller: _name,
                hint: 'مثلاً برنج طارم ۱۰ کیلویی',
                autofocus: _isNew,
                onChanged: (_) => setState(() => _error = null),
              ),
              ListRow(
                title: 'واحد',
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_unit, style: T.body.copyWith(color: C.secondary)),
                    const SizedBox(width: 6),
                    const Icon(
                      LucideIcons.chevronLeft,
                      size: 20,
                      color: C.tertiary,
                    ),
                  ],
                ),
                onTap: _pickUnit,
              ),
            ],
          ),
          Group(
            header: 'قیمت',
            footer: 'قیمت خرید اختیاری است؛ با هر «خریدم» خودکار حساب می‌شود.',
            children: [
              FieldRow(
                label: 'فروش هر $_unit',
                controller: _sale,
                hint: 'اختیاری',
                suffix: money,
                keyboardType: TextInputType.number,
                onChanged: (_) => setState(() => _error = null),
              ),
              FieldRow(
                label: 'خرید هر $_unit',
                controller: _buy,
                hint: 'اختیاری',
                suffix: money,
                keyboardType: TextInputType.number,
                onChanged: (_) => setState(() => _error = null),
              ),
            ],
          ),
          if (_isNew)
            Group(
              header: 'همین الان چقدر داری؟',
              footer: 'از این به بعد با هر خرید و فروش، موجودی خودش بالا و پایین می‌رود.',
              children: [
                FieldRow(
                  label: 'موجودی',
                  controller: _openQty,
                  hint: '۰',
                  suffix: _unit,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  onChanged: (_) => setState(() => _error = null),
                ),
                if (_openQty.text.trim().isNotEmpty && _buy.text.trim().isEmpty)
                  FieldRow(
                    label: 'خرید هر $_unit',
                    controller: _openCost,
                    hint: 'برای حساب سود',
                    suffix: money,
                    keyboardType: TextInputType.number,
                    onChanged: (_) => setState(() => _error = null),
                  ),
              ],
            ),
          Group(
            header: 'خبرم کن',
            footer: 'وقتی موجودی به این عدد برسد، در صفحه کالاها «رو به اتمام» نشانش می‌دهیم.',
            children: [
              FieldRow(
                label: 'کمتر از',
                controller: _min,
                hint: 'اختیاری',
                suffix: _unit,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                onChanged: (_) => setState(() => _error = null),
              ),
            ],
          ),
          if (profile.has(Capability.barcode))
            Group(
              header: 'بارکد',
              children: [
                FieldRow(
                  label: 'بارکد',
                  controller: _barcode,
                  hint: 'اختیاری',
                  ltr: true,
                  keyboardType: TextInputType.number,
                  onChanged: (_) => setState(() => _error = null),
                ),
              ],
            ),
          if (_error != null)
            Padding(
              padding: const EdgeInsetsDirectional.only(
                start: 16,
                end: 16,
                bottom: 16,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.only(top: 3),
                    child: Icon(
                      LucideIcons.triangleAlert,
                      size: 18,
                      color: C.danger,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _error!,
                      style: T.body.copyWith(color: C.danger),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
      bottomNavigationBar: BottomAction(
        child: PrimaryButton(
          label: _isNew ? 'ذخیره کالا' : 'ذخیره تغییرها',
          onPressed: _name.text.trim().isEmpty ? null : _save,
        ),
      ),
    );
  }
}

class _UnitPicker extends StatefulWidget {
  const _UnitPicker({required this.current});
  final String current;

  @override
  State<_UnitPicker> createState() => _UnitPickerState();
}

class _UnitPickerState extends State<_UnitPicker> {
  late final _custom = TextEditingController(
    text: commonUnits.contains(widget.current) ? '' : widget.current,
  );

  @override
  void dispose() {
    _custom.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: PageBar(title: Text('واحد', style: T.bodyStrong)),
    body: PageColumn(
      children: [
        const SizedBox(height: 12),
        Group(
          children: [
            for (final u in commonUnits)
              ChoiceRow(
                title: u,
                selected: u == widget.current,
                onTap: () => Navigator.of(context).pop(u),
              ),
          ],
        ),
        Group(
          header: 'واحد دیگر',
          footer: 'مثلاً شاخه، رول، طاقه.',
          children: [
            FieldRow(
              label: 'اسم واحد',
              controller: _custom,
              hint: 'بنویس',
              maxLength: 20,
              onChanged: (_) => setState(() {}),
            ),
          ],
        ),
      ],
    ),
    bottomNavigationBar: _custom.text.trim().isEmpty
        ? null
        : BottomAction(
            child: PrimaryButton(
              label: 'استفاده از «${_custom.text.trim()}»',
              onPressed: () => Navigator.of(context).pop(_custom.text.trim()),
            ),
          ),
  );
}
