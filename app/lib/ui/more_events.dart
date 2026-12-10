/// برگشت کالا (از یک فروش یا خرید ثبت‌شده) و «تولید کردم».
///
/// هر دو همان مسیر بقیه رویدادها را می‌روند: فرم ساده ← «درست است؟» ← تأیید.
library;

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../core/digits.dart';
import '../core/jalali.dart';
import '../core/money.dart';
import '../core/quantity.dart';
import '../ledger/drafts.dart';
import '../ledger/ledger.dart';
import 'event_flow.dart';
import 'pickers.dart';
import 'theme.dart';
import 'widgets.dart';

/// مقدار را می‌پرسد. null = لغو؛ [zeroLabel] دکمه‌ای برای «صفر» می‌گذارد.
Future<Qty?> _askQty(
  BuildContext context, {
  required String title,
  required String unit,
  Qty? initial,
  Qty? max,
  String? zeroLabel,
}) {
  final c = TextEditingController(
    text: initial == null || !initial.isPositive ? '' : initial.format(),
  );
  String? error;
  return showDialog<Qty>(
    context: context,
    builder: (d) => StatefulBuilder(
      builder: (d, set) {
        void done() {
          final q = Qty.tryParse(c.text);
          if (q == null || !q.isPositive) {
            set(() => error = 'مقدار را درست بنویس؛ بیشتر از صفر.');
          } else if (max != null && q.compareTo(max) > 0) {
            set(() => error = 'بیشتر از ${max.format()} $unit نمی‌شود.');
          } else {
            Navigator.of(d).pop(q);
          }
        }

        return AlertDialog(
          title: Text(title, style: T.title),
          content: TextField(
            controller: c,
            autofocus: true,
            style: T.body,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onSubmitted: (_) => done(),
            decoration: InputDecoration(suffixText: unit, errorText: error),
          ),
          actions: [
            if (zeroLabel != null)
              TextButton(
                onPressed: () => Navigator.of(d).pop(Qty.milli(0)),
                child: Text(
                  zeroLabel,
                  style: T.body.copyWith(color: C.secondary),
                ),
              ),
            TextButton(
              onPressed: done,
              child: Text('تأیید', style: T.bodyStrong.copyWith(color: C.tint)),
            ),
          ],
        );
      },
    ),
  );
}

void _toConfirm(
  BuildContext context,
  EventDraft draft,
  void Function(String) onError,
) {
  final app = AppScope.of(context);
  try {
    final preview = app.ledger.preview(draft);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ConfirmScreen(draft: draft, preview: preview),
      ),
    );
  } on LedgerException catch (e) {
    onError(e.message);
  }
}

// ───────── برگشت کالا ─────────

enum _Refund { account, cash, card }

class ReturnScreen extends StatefulWidget {
  const ReturnScreen({super.key, required this.eventId});

  /// فاکتور فروش یا خرید اصلی.
  final String eventId;

  @override
  State<ReturnScreen> createState() => _ReturnScreenState();
}

class _ReturnScreenState extends State<ReturnScreen> {
  late EventInfo _event;
  late List<EventLineInfo> _lines;

  /// برای هر سطر: چقدرش هنوز قابل برگشت است، و چقدرش الان برمی‌گردد.
  final _left = <Qty>[], _back = <Qty>[];
  _Refund _refund = _Refund.cash;
  String? _error;
  bool _loaded = false;

  bool get _isSale => _event.kind == LedgerKind.sale;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loaded) return;
    _loaded = true;
    final l = AppScope.of(context).ledger;
    _event = l.event(widget.eventId);
    _lines = l.eventLines(widget.eventId);
    final returned = Map.of(l.returnedQty(widget.eventId));
    for (final x in _lines) {
      // برگشتی‌های قبلی از اولین سطرهای همان کالا کم می‌شود
      final done = returned[x.itemId] ?? Qty.milli(0);
      final used = done.compareTo(x.qty) > 0 ? x.qty : done;
      returned[x.itemId] = done - used;
      _left.add(x.qty - used);
      _back.add(x.qty - used);
    }
    if (_event.partyId != null) _refund = _Refund.account;
  }

  List<InvoiceLine> get _draftLines => [
    for (var i = 0; i < _lines.length; i++)
      if (_back[i].isPositive)
        InvoiceLine(
          itemId: _lines[i].itemId,
          qty: _back[i],
          unitPrice: _lines[i].unitPrice,
          // سهم همین مقدار از تخفیفی که در فاکتور اصلی خورده بود
          discount: _lines[i].discount.isZero
              ? null
              : Discount.amount(
                  Money.fromRial(
                    (BigInt.from(_lines[i].discount.rialInt) *
                                BigInt.from(_back[i].milli) +
                            BigInt.from(_lines[i].qty.milli ~/ 2)) ~/
                        BigInt.from(_lines[i].qty.milli),
                  ),
                ),
        ),
  ];

  InvoiceDraft _draft(List<Settlement> payments) => _isSale
      ? SaleReturnDraft(
          lines: _draftLines,
          payments: payments,
          partyId: _event.partyId,
          originalId: _event.id,
        )
      : PurchaseReturnDraft(
          lines: _draftLines,
          payments: payments,
          partyId: _event.partyId,
          originalId: _event.id,
        );

  Money? get _total {
    if (_draftLines.isEmpty) return null;
    try {
      return AppScope.of(context).ledger.quote(_draft(const [])).totalMoney;
    } on LedgerException {
      return null;
    }
  }

  Future<void> _edit(int i) async {
    final x = _lines[i];
    final q = await _askQty(
      context,
      title: 'چقدر «${x.itemName}» برگشت؟',
      unit: x.unit,
      initial: _back[i],
      max: _left[i],
      zeroLabel: 'این برنگشت',
    );
    if (q == null) return;
    setState(() {
      _back[i] = q;
      _error = null;
    });
  }

  void _next() {
    final total = _total;
    if (total == null) {
      setState(() => _error = 'دست‌کم یک کالا باید برگشته باشد.');
      return;
    }
    _toConfirm(
      context,
      _draft(switch (_refund) {
        _Refund.account => const [],
        _Refund.cash => [Settlement.cash(total)],
        _Refund.card => [Settlement.bank(total)],
      }),
      (m) => setState(() => _error = m),
    );
  }

  @override
  Widget build(BuildContext context) {
    final unit = AppScope.of(context).profile!.unit;
    final total = _total;
    final nothingLeft = _left.every((q) => !q.isPositive);
    return Scaffold(
      appBar: const PageBar(),
      body: PageColumn(
        children: [
          LargeTitle(
            _isSale ? 'مشتری پس آورد' : 'پس دادم',
            subtitle: [
              if (_event.partyName != null) _event.partyName!,
              '${_isSale ? 'فروش' : 'خرید'} ${formatJalali(_event.date.toLocal())}',
              if (_event.seq != null) 'شماره ${toFaDigits('${_event.seq}')}',
            ].join('، '),
          ),
          if (nothingLeft)
            const Group(
              children: [
                ListRow(
                  title: 'همه کالاهای این فاکتور قبلاً برگشته‌اند.',
                  leading: IconBadge(LucideIcons.undo2, C.gray),
                ),
              ],
            )
          else ...[
            Group(
              header: 'چه چیزی برگشت؟',
              footer: 'روی هر کالا بزن تا مقدار برگشتی را عوض کنی.',
              children: [
                for (var i = 0; i < _lines.length; i++)
                  if (_left[i].isPositive)
                    ListRow(
                      title: _lines[i].itemName,
                      subtitle: _back[i].isPositive
                          ? '${_back[i].format()} از ${_left[i].format()} ${_lines[i].unit}'
                          : 'برنگشت',
                      onTap: () => _edit(i),
                    ),
              ],
            ),
            Group(
              header: total == null
                  ? 'پولش چه شد؟'
                  : 'جمع ${total.format(unit: unit)}. پولش چه شد؟',
              children: [
                if (_event.partyId != null)
                  ChoiceRow(
                    title: _isSale
                        ? 'از حسابش کم شود'
                        : 'از بدهی‌ام به او کم شود',
                    selected: _refund == _Refund.account,
                    onTap: () => setState(() => _refund = _Refund.account),
                  ),
                ChoiceRow(
                  title: _isSale ? 'نقد پس دادم' : 'نقد پس گرفتم',
                  selected: _refund == _Refund.cash,
                  onTap: () => setState(() => _refund = _Refund.cash),
                ),
                ChoiceRow(
                  title: 'کارت یا واریز',
                  selected: _refund == _Refund.card,
                  onTap: () => setState(() => _refund = _Refund.card),
                ),
              ],
            ),
          ],
          if (_error != null) ErrorNote(_error!),
        ],
      ),
      bottomNavigationBar: nothingLeft
          ? null
          : BottomAction(
              child: PrimaryButton(label: 'ادامه', onPressed: _next),
            ),
    );
  }
}

// ───────── تولید کردم ─────────

class ProduceScreen extends StatefulWidget {
  const ProduceScreen({super.key});

  @override
  State<ProduceScreen> createState() => _ProduceScreenState();
}

class _ProduceScreenState extends State<ProduceScreen> {
  ItemInfo? _output;
  final _qty = TextEditingController();
  final _inputs = <(ItemInfo, Qty)>[];
  String? _error;

  @override
  void dispose() {
    _qty.dispose();
    super.dispose();
  }

  Future<ItemInfo?> _pickItem() async {
    final l = AppScope.of(context).ledger;
    final id = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const ItemPicker(kind: ItemKind.goods)),
    );
    return id == null ? null : l.item(id);
  }

  Future<void> _pickOutput() async {
    final item = await _pickItem();
    if (item == null) return;
    setState(() {
      _output = item;
      _error = null;
    });
  }

  Future<void> _addInput() async {
    final item = await _pickItem();
    if (item == null || !mounted) return;
    if (_inputs.any((x) => x.$1.id == item.id)) {
      setState(() => _error = '«${item.name}» را قبلاً اضافه کرده‌ای.');
      return;
    }
    final q = await _askQty(
      context,
      title: 'چقدر «${item.name}» مصرف شد؟',
      unit: item.unit,
    );
    if (q == null) return;
    setState(() {
      _inputs.add((item, q));
      _error = null;
    });
  }

  Future<void> _editInput(int i) async {
    final (item, qty) = _inputs[i];
    final q = await _askQty(
      context,
      title: 'چقدر «${item.name}» مصرف شد؟',
      unit: item.unit,
      initial: qty,
      zeroLabel: 'حذف',
    );
    if (q == null) return;
    setState(() {
      if (q.isPositive) {
        _inputs[i] = (item, q);
      } else {
        _inputs.removeAt(i);
      }
      _error = null;
    });
  }

  void _next() {
    final out = _output, q = Qty.tryParse(_qty.text);
    final problem = out == null
        ? 'بگو چه ساختی.'
        : q == null || !q.isPositive
        ? 'بنویس چقدر ساختی.'
        : _inputs.isEmpty
        ? 'دست‌کم یک ماده مصرف‌شده اضافه کن.'
        : null;
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    _toConfirm(
      context,
      ProduceDraft(
        inputs: [for (final (item, qty) in _inputs) StockLine(item.id, qty)],
        outputItemId: out!.id,
        outputQty: q!,
      ),
      (m) => setState(() => _error = m),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppScope.of(context).ledger;
    return Scaffold(
      appBar: const PageBar(),
      body: PageColumn(
        children: [
          LargeTitle(
            'تولید کردم',
            subtitle: formatJalaliWithWeekday(DateTime.now()),
          ),
          Group(
            header: 'چه ساختی؟',
            children: [
              ListRow(
                title: _output?.name ?? 'انتخاب محصول',
                titleStyle: _output == null
                    ? T.body.copyWith(color: C.tint)
                    : null,
                leading: IconBadge(
                  LucideIcons.factory,
                  _output == null ? C.tint : C.brown,
                ),
                onTap: _pickOutput,
              ),
              FieldRow(
                label: 'چقدر',
                controller: _qty,
                hint: '۰',
                suffix: _output?.unit,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                onChanged: (_) => setState(() => _error = null),
              ),
            ],
          ),
          Group(
            header: 'چه چیزهایی مصرف شد؟',
            footer:
                'مواد از انبار کم می‌شود و محصول با همان بها به انبار می‌آید.',
            children: [
              for (var i = 0; i < _inputs.length; i++)
                ListRow(
                  title: _inputs[i].$1.name,
                  subtitle:
                      '${_inputs[i].$2.format()} ${_inputs[i].$1.unit}، '
                      'در انبار ${l.stock(_inputs[i].$1.id).qty.format()}',
                  onTap: () => _editInput(i),
                ),
              ListRow(
                title: _inputs.isEmpty ? 'افزودن ماده' : 'ماده دیگر',
                titleStyle: T.body.copyWith(color: C.tint),
                leading: const IconBadge(LucideIcons.plus, C.tint),
                showChevron: false,
                onTap: _addInput,
              ),
            ],
          ),
          if (_error != null) ErrorNote(_error!),
        ],
      ),
      bottomNavigationBar: BottomAction(
        child: PrimaryButton(label: 'ادامه', onPressed: _next),
      ),
    );
  }
}
