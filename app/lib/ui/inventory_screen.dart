/// کالاها و انبار: فهرست کالاها، صفحه هر کالا (موجودی، ورود و خروج)،
/// شمارش انبار و ثبت خرابی. هر تغییر موجودی اول پیش‌نمایش می‌شود، بعد تأیید.
library;

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../core/business.dart';
import '../core/digits.dart';
import '../core/jalali.dart';
import '../core/money.dart';
import '../core/quantity.dart';
import '../ledger/chart.dart';
import '../ledger/drafts.dart';
import '../ledger/ledger.dart';
import 'item_form.dart';
import 'theme.dart';
import 'widgets.dart';

class InventoryScreen extends StatefulWidget {
  const InventoryScreen({super.key});

  @override
  State<InventoryScreen> createState() => _InventoryScreenState();
}

class _InventoryScreenState extends State<InventoryScreen> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _newItem() async {
    final id = await Navigator.of(context)
        .push<String>(MaterialPageRoute(builder: (_) => const ItemForm()));
    if (id != null && mounted) _open(id);
  }

  void _open(String id) => Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => ItemScreen(itemId: id)));

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final l = app.ledger;
    final unit = app.profile!.unit;
    final levels = {for (final r in l.stockList()) r.itemId: r};
    final all = l.items(kind: ItemKind.goods);
    final shown = _search.text.trim().isEmpty
        ? all
        : l.items(query: _search.text, kind: ItemKind.goods);
    final low = all.where((i) => levels[i.id]?.isLow ?? false).toList();
    final total = levels.values.fold(Money.zero, (s, r) => s + r.level.value);

    Widget qtyOf(ItemInfo i, {bool alarm = false}) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '${levels[i.id]?.level.qty.format() ?? '۰'} ${i.unit}',
          style: T.bodyStrong.copyWith(color: alarm ? C.danger : C.label),
        ),
        const SizedBox(width: 6),
        const Icon(LucideIcons.chevronLeft, size: 20, color: C.tertiary),
      ],
    );

    return Scaffold(
      appBar: const PageBar(),
      body: PageColumn(
        children: [
          LargeTitle(
            'کالاها',
            subtitle: all.isEmpty
                ? null
                : '${toFaDigits('${all.length}')} کالا، ارزش انبار ${total.format(unit: unit)}',
          ),
          if (all.isEmpty)
            const Group(
              footer:
                  'هر کالا را یک بار تعریف کن. بعد با «خریدم» و «فروختم»، '
                  'موجودی‌اش خودش بالا و پایین می‌رود.',
              children: [
                ListRow(
                  title: 'هنوز کالایی تعریف نکرده‌ای',
                  leading: IconBadge(LucideIcons.package, C.gray),
                ),
              ],
            )
          else ...[
            Padding(
              padding: const EdgeInsets.only(bottom: 20),
              child: TextField(
                controller: _search,
                style: T.body,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  hintText: app.profile!.has(Capability.barcode)
                      ? 'جست‌وجوی اسم یا بارکد'
                      : 'جست‌وجوی کالا',
                  prefixIcon: const Icon(
                    LucideIcons.search,
                    size: 20,
                    color: C.secondary,
                  ),
                ),
              ),
            ),
            if (low.isNotEmpty && _search.text.trim().isEmpty)
              Group(
                header: 'رو به اتمام',
                children: [
                  for (final i in low)
                    ListRow(
                      title: i.name,
                      leading: const IconBadge(
                        LucideIcons.triangleAlert,
                        C.danger,
                      ),
                      trailing: qtyOf(i, alarm: true),
                      onTap: () => _open(i.id),
                    ),
                ],
              ),
            Group(
              header: _search.text.trim().isEmpty ? 'همه کالاها' : null,
              children: [
                if (shown.isEmpty)
                  const ListRow(title: 'کالایی با این اسم پیدا نشد')
                else
                  for (final i in shown)
                    ListRow(
                      title: i.name,
                      subtitle: i.salePrice == null
                          ? null
                          : 'فروش ${i.salePrice!.format(unit: unit)}',
                      trailing: qtyOf(
                        i,
                        alarm: levels[i.id]?.level.qty.isNegative ?? false,
                      ),
                      onTap: () => _open(i.id),
                    ),
              ],
            ),
          ],
        ],
      ),
      bottomNavigationBar: BottomAction(
        child: PrimaryButton(
          label: 'کالای تازه',
          icon: LucideIcons.plus,
          onPressed: _newItem,
        ),
      ),
    );
  }
}

/// صفحه یک کالا: موجودی، ارزش، و همه ورود و خروج‌ها.
class ItemScreen extends StatelessWidget {
  const ItemScreen({super.key, required this.itemId});
  final String itemId;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final l = app.ledger;
    final profile = app.profile!;
    final unit = profile.unit;
    final item = l.item(itemId);
    final level = l.stock(itemId);
    final low =
        item.minStock != null && level.qty.compareTo(item.minStock!) <= 0;
    final history = l.kardex(itemId).reversed.toList();
    final warehouses = l.warehouses();
    String q(Qty x) => '${x.format()} ${item.unit}';

    Widget value(String text, {Color color = C.secondary}) =>
        Text(text, style: T.body.copyWith(color: color));

    return Scaffold(
      appBar: PageBar(
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<String>(
                builder: (_) => ItemForm(itemId: itemId),
              ),
            ),
            child: Text('ویرایش', style: T.body.copyWith(color: C.tint)),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: PageColumn(
        children: [
          LargeTitle(item.name, subtitle: 'واحد: ${item.unit}'),
          Group(
            footer: low
                ? 'موجودی به حداقلی که گفته بودی (${q(item.minStock!)}) رسیده.'
                : null,
            children: [
              ListRow(
                title: 'موجودی',
                trailing: Text(
                  q(level.qty),
                  style: T.title.copyWith(
                    color: low || level.qty.isNegative ? C.danger : C.label,
                  ),
                ),
              ),
              ListRow(
                title: 'ارزش به قیمت خرید',
                trailing: value(level.value.format(unit: unit)),
              ),
              if (level.averageCost != null)
                ListRow(
                  title: 'میانگین قیمت خرید',
                  trailing: value(
                    _round(level.averageCost!).format(unit: unit),
                  ),
                ),
              if (item.salePrice != null)
                ListRow(
                  title: 'قیمت فروش',
                  trailing: value(item.salePrice!.format(unit: unit)),
                ),
            ],
          ),
          if (profile.has(Capability.multiLocation) && warehouses.length > 1)
            Group(
              header: 'در هر انبار',
              children: [
                for (final w in warehouses)
                  ListRow(
                    title: w.name,
                    trailing: value(q(l.stock(itemId, warehouseId: w.id).qty)),
                  ),
              ],
            ),
          Group(
            children: [
              ListRow(
                title: 'شمردم؛ موجودی را درست کن',
                subtitle: 'اگر عدد واقعی با برنامه فرق دارد',
                leading: const IconBadge(LucideIcons.clipboardCheck, C.teal),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) =>
                        AdjustScreen(itemId: itemId, mode: AdjustMode.count),
                  ),
                ),
              ),
              ListRow(
                title: 'خراب شد یا مصرف شد',
                subtitle: 'از انبار کم می‌شود، بدون فروش',
                leading: const IconBadge(LucideIcons.packageMinus, C.pink),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) =>
                        AdjustScreen(itemId: itemId, mode: AdjustMode.waste),
                  ),
                ),
              ),
            ],
          ),
          Group(
            header: 'ورود و خروج',
            children: [
              if (history.isEmpty)
                const ListRow(title: 'هنوز ورود و خروجی ثبت نشده')
              else
                for (final h in history)
                  ListRow(
                    title: _kindLabel(h.kind),
                    subtitle: formatJalali(h.date.toLocal()),
                    trailing: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          '${h.qty.isNegative ? 'خروج' : 'ورود'} ${q(Qty.milli(h.qty.milli.abs()))}',
                          style: T.bodyStrong.copyWith(
                            color: h.qty.isNegative ? C.label : C.green,
                          ),
                        ),
                        Text(
                          'مانده ${h.balanceQty.format()}',
                          style: T.footnote,
                        ),
                      ],
                    ),
                  ),
            ],
          ),
        ],
      ),
    );
  }
}

/// برچسب روزمره برای ورود و خروج انبار.
String _kindLabel(LedgerKind k) => switch (k) {
  LedgerKind.purchase => 'خریدم',
  LedgerKind.sale => 'فروختم',
  LedgerKind.saleReturn => 'مشتری پس آورد',
  LedgerKind.purchaseReturn => 'به فروشنده پس دادم',
  LedgerKind.openingStock => 'موجودی اول',
  LedgerKind.stockCount => 'شمارش انبار',
  LedgerKind.consume => 'خراب شد / مصرف شد',
  LedgerKind.transfer => 'جابه‌جایی بین انبارها',
  LedgerKind.produce => 'تولید',
  _ => k.label,
};

/// میانگین را برای نمایش به ریال صحیح گرد می‌کند (حساب‌ها دقیق می‌مانند).
Money _round(Money m) => Money.fromRial(m.rial.round().toBigInt());

enum AdjustMode { count, waste }

/// شمارش یا ثبت خرابی: کاربر عدد می‌دهد، اثر را می‌بیند، بعد تأیید می‌کند.
class AdjustScreen extends StatefulWidget {
  const AdjustScreen({super.key, required this.itemId, required this.mode});
  final String itemId;
  final AdjustMode mode;

  @override
  State<AdjustScreen> createState() => _AdjustScreenState();
}

class _AdjustScreenState extends State<AdjustScreen> {
  final _qty = TextEditingController();

  @override
  void dispose() {
    _qty.dispose();
    super.dispose();
  }

  EventDraft? _draft(Qty? q) {
    if (q == null) return null;
    return switch (widget.mode) {
      AdjustMode.count => StockCountDraft(
        counts: {widget.itemId: q},
        warehouseId: mainWarehouseId,
      ),
      AdjustMode.waste =>
        q.isPositive
            ? ConsumeDraft(lines: [StockLine(widget.itemId, q)])
            : null,
    };
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final l = app.ledger;
    final unit = app.profile!.unit;
    final item = l.item(widget.itemId);
    final current = l.stock(widget.itemId, warehouseId: mainWarehouseId).qty;
    final q = Qty.tryParse(_qty.text);
    final draft = _qty.text.trim().isEmpty || q == null || q.isNegative
        ? null
        : _draft(q);

    Preview? preview;
    String? error;
    if (draft != null) {
      try {
        preview = l.preview(draft);
      } on LedgerException catch (e) {
        error = e.message;
      }
    }
    final isCount = widget.mode == AdjustMode.count;
    final noChange = isCount && q != null && q == current;

    String? effect;
    if (preview != null && preview.stock.isNotEmpty) {
      final m = preview.stock.single;
      final n = '${Qty.milli(m.qty.milli.abs()).format()} ${item.unit}';
      final v = Money.fromRial(m.value.rial.abs().toBigInt())
          .format(unit: unit);
      effect = m.qty.isNegative
          ? '$n از انبار کم می‌شود (ارزش $v).'
          : '$n به انبار اضافه می‌شود (ارزش $v).';
    } else if (noChange) {
      effect = 'با برنامه یکی است؛ فقط تاریخ شمارش ثبت می‌شود.';
    }

    return Scaffold(
      appBar: PageBar(
        title: Text(
          isCount ? 'شمارش' : 'خراب شد یا مصرف شد',
          style: T.bodyStrong,
        ),
      ),
      body: PageColumn(
        children: [
          LargeTitle(
            item.name,
            subtitle: 'الان در برنامه: ${current.format()} ${item.unit}',
          ),
          Group(
            footer: isCount
                ? 'عددی را بنویس که همین الان در قفسه می‌بینی.'
                : 'چند ${item.unit} از بین رفت یا مصرف شد؟',
            children: [
              FieldRow(
                label: isCount ? 'شمردم' : 'مقدار',
                controller: _qty,
                hint: '۰',
                suffix: item.unit,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                error:
                    _qty.text.trim().isNotEmpty && (q == null || q.isNegative),
                onChanged: (_) => setState(() {}),
              ),
            ],
          ),
          if (effect != null || error != null)
            Group(
              children: [
                ListRow(
                  title: error ?? effect!,
                  leading: IconBadge(
                    error != null
                        ? LucideIcons.triangleAlert
                        : LucideIcons.packageMinus,
                    error != null ? C.danger : C.gray,
                  ),
                ),
              ],
            ),
        ],
      ),
      bottomNavigationBar: BottomAction(
        child: PrimaryButton(
          label: isCount ? 'ثبت شمارش' : 'ثبت',
          onPressed: draft == null || error != null
              ? null
              : () {
                  l.post(draft);
                  app.ledgerChanged();
                  showNote(
                    context,
                    isCount ? 'شمارش ثبت شد.' : 'از انبار کم شد.',
                  );
                  Navigator.of(context).pop();
                },
        ),
      ),
    );
  }
}
