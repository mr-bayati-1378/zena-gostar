/// ثبت رویداد: «فروختم، خریدم، کار انجام دادم، پول گرفتم، پول دادم، خرج کردم».
///
/// همه یک مسیر دارند: فرم ساده ← «درست است؟» (اثرها به زبان روزمره) ← تأیید.
/// تا قبل از تأیید هیچ چیزی ثبت نمی‌شود.
library;

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../core/business.dart';
import '../core/jalali.dart';
import '../core/money.dart';
import '../core/quantity.dart';
import '../ledger/chart.dart';
import '../ledger/drafts.dart';
import '../ledger/ledger.dart';
import 'common.dart';
import 'pickers.dart';
import 'theme.dart';
import 'widgets.dart';

enum _Pay { cash, card, credit, cheque, mixed }

class _Line {
  _Line(this.item, this.qty, this.price);
  final ItemInfo item;
  Qty qty;
  Money price;
  Money get total =>
      Money.fromRial((price.rial * qty.value).round().toBigInt());
}

/// یک سطر کالا در پیش‌نویسی که دستیار ساخته.
class PrefillLine {
  const PrefillLine({required this.itemId, required this.qty, this.unitPrice});
  final String itemId;
  final Qty qty;

  /// خالی = قیمت پیش‌فرض کالا.
  final Money? unitPrice;
}

enum PrefillPay { cash, card, credit, cheque }

/// پیش‌نویسی که دستیار هوشمند یا عکس فاکتور ساخته. فقط فرم را پر می‌کند؛
/// کاربر می‌بیند، اصلاح می‌کند و خودش تأیید می‌کند.
class EventPrefill {
  const EventPrefill({
    this.partyId,
    this.unknownParty,
    this.lines = const [],
    this.unknownItems = const [],
    this.amount,
    this.discount,
    this.pay,
    this.chequeNumber,
    this.chequeBank,
    this.chequeDue,
    this.category,
    this.note,
    this.source = DraftSource.ai,
  });
  final String? partyId;

  /// اسمی که دستیار شنیده ولی در طرف حساب‌ها نیست.
  final String? unknownParty;
  final List<PrefillLine> lines;

  /// کالاهایی که دستیار شنیده ولی تعریف نشده‌اند.
  final List<String> unknownItems;
  final Money? amount;
  final Money? discount;
  final PrefillPay? pay;
  final String? chequeNumber, chequeBank, chequeDue;
  final ExpenseCategory? category;
  final String? note;
  final DraftSource source;
}

class EventFlow extends StatefulWidget {
  const EventFlow({super.key, required this.kind, this.partyId, this.prefill});

  final EventPrefill? prefill;

  /// یکی از: sale، purchase، service، receive، pay، expense.
  final LedgerKind kind;
  final String? partyId;

  @override
  State<EventFlow> createState() => _EventFlowState();
}

class _EventFlowState extends State<EventFlow> {
  late String? _partyId = widget.partyId;
  final _lines = <_Line>[];
  final _amount = TextEditingController();
  final _discount = TextEditingController();
  final _note = TextEditingController();
  final _cash = TextEditingController();
  final _card = TextEditingController();
  final _chqNumber = TextEditingController();
  final _chqBank = TextEditingController();
  final _chqDue = TextEditingController();
  final _chqAmount = TextEditingController();
  _Pay _pay = _Pay.cash;
  ExpenseCategory _category = ExpenseCategory.other;
  String? _error;

  bool _prefilled = false;

  DraftSource get _source => widget.prefill?.source ?? DraftSource.user;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final f = widget.prefill;
    if (f == null || _prefilled) return;
    _prefilled = true;
    final app = AppScope.of(context);
    final profile = app.profile!;
    final unit = profile.unit;
    String text(Money? m) =>
        m == null || m.isZero ? '' : m.format(unit: unit, withUnit: false);
    _partyId ??= f.partyId;
    for (final l in f.lines) {
      final item = app.ledger.item(l.itemId);
      _lines.add(
        _Line(item, l.qty, l.unitPrice ?? _defaultPrice(app.ledger, item)),
      );
    }
    _amount.text = text(f.amount);
    _discount.text = text(f.discount);
    _note.text = f.note ?? '';
    _chqNumber.text = f.chequeNumber ?? '';
    _chqBank.text = f.chequeBank ?? '';
    _chqDue.text = f.chequeDue ?? '';
    if (f.category != null) _category = f.category!;
    final canCredit =
        profile.has(Capability.credit) &&
        kind != LedgerKind.receive &&
        kind != LedgerKind.pay;
    final canCheque =
        profile.has(Capability.cheques) && kind != LedgerKind.expense;
    _pay = switch (f.pay) {
      PrefillPay.card => _Pay.card,
      PrefillPay.credit when canCredit => _Pay.credit,
      PrefillPay.cheque when canCheque => _Pay.cheque,
      _ => _Pay.cash,
    };
  }

  Money _defaultPrice(Ledger l, ItemInfo item) {
    final price = kind == LedgerKind.sale
        ? item.salePrice
        : (item.purchasePrice ?? l.stock(item.id).averageCost);
    return price == null ? Money.zero : _wholeRial(price);
  }

  LedgerKind get kind => widget.kind;
  bool get _isInvoice => kind == LedgerKind.sale || kind == LedgerKind.purchase;

  /// پول به ما می‌رسد (فروش، خدمت، دریافت) یا از ما می‌رود.
  bool get _incoming =>
      kind == LedgerKind.sale ||
      kind == LedgerKind.service ||
      kind == LedgerKind.receive;

  @override
  void dispose() {
    for (final c in [
      _amount,
      _discount,
      _note,
      _cash,
      _card,
      _chqNumber,
      _chqBank,
      _chqDue,
      _chqAmount,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  void _touch() => setState(() => _error = null);

  // ───────── ساخت پیش‌نویس ─────────

  /// مبلغ نهایی (با تخفیف و مالیات) برای محاسبه تسویه.
  Money _total(MoneyUnit unit) {
    final l = AppScope.of(context).ledger;
    if (_isInvoice) return l.quote(_invoice(unit, const [])).totalMoney;
    final a = readMoney(_amount.text, unit, 'مبلغ') ?? Money.zero;
    return kind == LedgerKind.service ? l.serviceTotal(a) : a;
  }

  InvoiceDraft _invoice(MoneyUnit unit, List<Settlement> payments) {
    final lines = [
      for (final l in _lines)
        InvoiceLine(itemId: l.item.id, qty: l.qty, unitPrice: l.price),
    ];
    final disc = readMoney(_discount.text, unit, 'تخفیف');
    final d = disc == null || disc.isZero ? null : Discount.amount(disc);
    final note = _note.text.trim().isEmpty ? null : _note.text.trim();
    return kind == LedgerKind.sale
        ? SaleDraft(
            lines: lines,
            payments: payments,
            partyId: _partyId, //
            invoiceDiscount: d,
            allowNegativeStock: true,
            note: note,
            source: _source,
          )
        : PurchaseDraft(
            lines: lines,
            payments: payments,
            partyId: _partyId,
            invoiceDiscount: d,
            note: note,
            source: _source,
          );
  }

  NewCheque _cheque(MoneyUnit unit, Money fallbackAmount) {
    final due = readJalali(_chqDue.text);
    if (_chqNumber.text.trim().isEmpty) {
      throw const FormatException('شماره چک را بنویس.');
    }
    if (_chqBank.text.trim().isEmpty) {
      throw const FormatException('اسم بانک چک را بنویس.');
    }
    if (due == null) {
      throw const FormatException('تاریخ چک را مثل ۱۴۰۵/۱۰/۱۵ بنویس.');
    }
    return NewCheque(
      number: _chqNumber.text,
      bank: _chqBank.text,
      dueDate: due,
      amount: readMoney(_chqAmount.text, unit, 'مبلغ چک') ?? fallbackAmount,
    );
  }

  List<Settlement> _payments(MoneyUnit unit, Money total) => switch (_pay) {
    _Pay.cash => [Settlement.cash(total)],
    _Pay.card => [Settlement.bank(total)],
    _Pay.credit => const [],
    _Pay.cheque => [_cheque(unit, total)],
    _Pay.mixed => [
      if (readMoney(_cash.text, unit, 'مبلغ نقد') case final c? when !c.isZero)
        Settlement.cash(c),
      if (readMoney(_card.text, unit, 'مبلغ کارت') case final c? when !c.isZero)
        Settlement.bank(c),
      if (_chqNumber.text.trim().isNotEmpty ||
          _chqAmount.text.trim().isNotEmpty)
        _cheque(unit, Money.zero),
    ],
  };

  EventDraft _draft(MoneyUnit unit) {
    final note = _note.text.trim().isEmpty ? null : _note.text.trim();
    if (_isInvoice) {
      if (_lines.isEmpty) {
        throw const FormatException('دست‌کم یک کالا اضافه کن.');
      }
      return _invoice(unit, _payments(unit, _total(unit)));
    }
    final amount = readMoney(_amount.text, unit, 'مبلغ');
    if (amount == null || amount.isZero) {
      throw const FormatException('مبلغ را بنویس.');
    }
    switch (kind) {
      case LedgerKind.service:
        return ServiceDraft(
          amount: amount,
          payments: _payments(unit, _total(unit)),
          partyId: _partyId,
          note: note,
          source: _source,
        );
      case LedgerKind.receive:
        return ReceiveDraft(
          payments: _payments(unit, amount),
          partyId: _partyId,
          note: note,
          source: _source,
        );
      case LedgerKind.pay:
        if (_partyId == null) {
          throw const FormatException('بگو به چه کسی پول دادی.');
        }
        return PayDraft(
          payments: _payments(unit, amount),
          partyId: _partyId!,
          note: note,
          source: _source,
        );
      case LedgerKind.expense:
        return ExpenseDraft(
          amount: amount,
          category: _category,
          payments: _payments(unit, amount),
          note: note,
          source: _source,
        );
      default:
        throw StateError('نوع رویداد پشتیبانی نمی‌شود: $kind');
    }
  }

  void _next() {
    final app = AppScope.of(context);
    try {
      final draft = _draft(app.profile!.unit);
      final preview = app.ledger.preview(draft);
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ConfirmScreen(draft: draft, preview: preview),
        ),
      );
    } on FormatException catch (e) {
      setState(() => _error = e.message);
    } on LedgerException catch (e) {
      setState(() => _error = e.message);
    }
  }

  // ───────── کارهای صفحه ─────────

  Future<void> _pickParty() async {
    final id = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => PartyPicker(
          title: _partyTitle,
          initialQuery: _partyId == null ? widget.prefill?.unknownParty : null,
        ),
      ),
    );
    if (id != null) {
      setState(() {
        _partyId = id;
        _error = null;
      });
    }
  }

  Future<void> _addLine() async {
    final app = AppScope.of(context);
    final id = await Navigator.of(context)
        .push<String>(MaterialPageRoute(builder: (_) => const ItemPicker()));
    if (id == null || !mounted) return;
    final item = app.ledger.item(id);
    await _editLine(
      _Line(item, Qty.of(1), _defaultPrice(app.ledger, item)),
      isNew: true,
    );
  }

  Future<void> _editLine(_Line line, {bool isNew = false}) async {
    final result = await Navigator.of(context).push<_LineResult>(
      MaterialPageRoute(
        builder: (_) => _LineEditor(
          line: line,
          isNew: isNew,
          isSale: kind == LedgerKind.sale,
        ),
      ),
    );
    if (result == null) return;
    setState(() {
      _error = null;
      if (result == _LineResult.remove) {
        _lines.remove(line);
      } else if (isNew) {
        _lines.add(line);
      }
    });
  }

  String get _partyTitle => switch (kind) {
    LedgerKind.sale || LedgerKind.service => 'مشتری',
    LedgerKind.purchase => 'فروشنده',
    LedgerKind.receive => 'از چه کسی؟',
    _ => 'به چه کسی؟',
  };

  bool get _needsParty =>
      _pay == _Pay.credit ||
      _pay == _Pay.cheque ||
      _pay == _Pay.mixed ||
      kind == LedgerKind.pay;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final profile = app.profile!;
    final unit = profile.unit;
    final money = unit.label;
    final partyName = _partyId == null
        ? null
        : app.ledger.party(_partyId!).name;
    final canCredit =
        profile.has(Capability.credit) &&
        kind != LedgerKind.receive &&
        kind != LedgerKind.pay;
    final canCheque =
        profile.has(Capability.cheques) && kind != LedgerKind.expense;

    Money? total;
    try {
      if (!_isInvoice || _lines.isNotEmpty) total = _total(unit);
    } on Exception {
      total = null;
    }

    final got = _incoming ? 'گرفتی' : 'دادی';
    return Scaffold(
      appBar: const PageBar(),
      body: PageColumn(
        children: [
          LargeTitle(
            kindLabel(kind),
            subtitle: formatJalaliWithWeekday(DateTime.now()),
          ),
          if (widget.prefill case final f?)
            Group(
              header: f.source == DraftSource.ocr
                  ? 'از روی عکس فاکتور'
                  : 'پیش‌نویس دستیار',
              footer: 'هنوز چیزی ثبت نشده. نگاه کن درست باشد، بعد ادامه بده.',
              children: [
                if (f.unknownItems.isEmpty &&
                    (f.unknownParty == null || _partyId != null))
                  const ListRow(
                    title: 'فرم را برایت پر کردم',
                    leading: IconBadge(LucideIcons.sparkles, C.tint),
                  ),
                for (final name in f.unknownItems)
                  ListRow(
                    title: 'کالای «$name» را پیدا نکردم',
                    subtitle: 'خودت از «کالای دیگر» اضافه‌اش کن',
                    leading: const IconBadge(
                      LucideIcons.triangleAlert,
                      C.orange,
                    ),
                  ),
                if (f.unknownParty != null && _partyId == null)
                  ListRow(
                    title: '«${f.unknownParty}» در طرف حساب‌ها نیست',
                    subtitle: 'بزن تا انتخاب یا ساخته شود',
                    leading: const IconBadge(
                      LucideIcons.triangleAlert,
                      C.orange,
                    ),
                    onTap: _pickParty,
                  ),
              ],
            ),
          if (_isInvoice)
            Group(
              header: kind == LedgerKind.sale ? 'چه فروختی؟' : 'چه خریدی؟',
              children: [
                for (final l in _lines)
                  ListRow(
                    title: l.item.name,
                    subtitle:
                        '${l.qty.format()} ${l.item.unit} × ${l.price.format(unit: unit)}',
                    trailing: Text(
                      l.total.format(unit: unit, withUnit: false),
                      style: T.amount,
                    ),
                    onTap: () => _editLine(l),
                  ),
                ListRow(
                  title: _lines.isEmpty ? 'افزودن کالا' : 'کالای دیگر',
                  titleStyle: T.body.copyWith(color: C.tint),
                  leading: const IconBadge(LucideIcons.plus, C.tint),
                  onTap: _addLine,
                  showChevron: false,
                ),
              ],
            )
          else
            Group(
              header: kind == LedgerKind.expense ? 'چقدر خرج شد؟' : 'چقدر؟',
              children: [
                FieldRow(
                  label: 'مبلغ',
                  controller: _amount,
                  hint: '۰',
                  suffix: money,
                  autofocus: true,
                  keyboardType: TextInputType.number,
                  onChanged: (_) => _touch(),
                ),
              ],
            ),
          if (kind == LedgerKind.expense)
            Group(
              header: 'برای چه؟',
              children: [
                for (final c in ExpenseCategory.values)
                  ChoiceRow(
                    title: c.label,
                    selected: c == _category,
                    onTap: () => setState(() => _category = c),
                  ),
              ],
            ),
          if (kind != LedgerKind.expense)
            Group(
              header: _partyTitle,
              footer: _needsParty && _partyId == null
                  ? null
                  : (kind == LedgerKind.receive && _partyId == null
                        ? 'اگر کسی را انتخاب نکنی، به‌عنوان درآمد متفرقه ثبت می‌شود.'
                        : null),
              children: [
                ListRow(
                  title:
                      partyName ??
                      (_needsParty ? 'انتخاب کن' : 'انتخاب نشده (لازم نیست)'),
                  titleStyle: partyName == null
                      ? T.body.copyWith(color: C.secondary)
                      : null,
                  leading: const IconBadge(LucideIcons.user, C.gray),
                  onTap: _pickParty,
                ),
              ],
            ),
          if (_isInvoice && _lines.isNotEmpty)
            Group(
              header: 'تخفیف',
              children: [
                FieldRow(
                  label: 'تخفیف کل',
                  controller: _discount,
                  hint: 'اختیاری',
                  suffix: money,
                  keyboardType: TextInputType.number,
                  onChanged: (_) => _touch(),
                ),
              ],
            ),
          Group(
            header: total == null || total.isZero
                ? 'چطور $got؟'
                : 'جمع ${total.format(unit: unit)}. چطور $got؟',
            children: [
              ChoiceRow(
                title: 'نقد',
                selected: _pay == _Pay.cash,
                onTap: () => setState(() => _pay = _Pay.cash),
              ),
              ChoiceRow(
                title: 'کارت یا واریز',
                selected: _pay == _Pay.card,
                onTap: () => setState(() => _pay = _Pay.card),
              ),
              if (canCredit)
                ChoiceRow(
                  title: 'نسیه',
                  subtitle: _incoming ? 'بعداً می‌گیرم' : 'بعداً می‌دهم',
                  selected: _pay == _Pay.credit,
                  onTap: () => setState(() => _pay = _Pay.credit),
                ),
              if (canCheque)
                ChoiceRow(
                  title: _incoming ? 'چک گرفتم' : 'چک دادم',
                  selected: _pay == _Pay.cheque,
                  onTap: () => setState(() => _pay = _Pay.cheque),
                ),
              if (canCredit)
                ChoiceRow(
                  title: 'چند جور',
                  subtitle: 'بخشی نقد، بخشی کارت، باقی نسیه',
                  selected: _pay == _Pay.mixed,
                  onTap: () => setState(() => _pay = _Pay.mixed),
                ),
            ],
          ),
          if (_pay == _Pay.mixed)
            Group(
              footer: 'هرچه باقی بماند نسیه حساب می‌شود.',
              children: [
                FieldRow(
                  label: 'نقد',
                  controller: _cash,
                  hint: '۰',
                  suffix: money,
                  keyboardType: TextInputType.number,
                  onChanged: (_) => _touch(),
                ),
                FieldRow(
                  label: 'کارت',
                  controller: _card,
                  hint: '۰',
                  suffix: money,
                  keyboardType: TextInputType.number,
                  onChanged: (_) => _touch(),
                ),
              ],
            ),
          if (_pay == _Pay.cheque || (_pay == _Pay.mixed && canCheque))
            Group(
              header: _pay == _Pay.mixed ? 'چک (اگر هست)' : 'مشخصات چک',
              children: [
                FieldRow(
                  label: 'شماره چک',
                  controller: _chqNumber,
                  ltr: true,
                  keyboardType: TextInputType.number,
                  maxLength: 20,
                  onChanged: (_) => _touch(),
                ),
                FieldRow(
                  label: 'بانک',
                  controller: _chqBank,
                  hint: 'مثلاً ملت',
                  maxLength: 30,
                  onChanged: (_) => _touch(),
                ),
                FieldRow(
                  label: 'تاریخ چک',
                  controller: _chqDue,
                  hint: '۱۴۰۵/۱۰/۱۵',
                  keyboardType: TextInputType.datetime,
                  maxLength: 10,
                  onChanged: (_) => _touch(),
                ),
                if (_pay == _Pay.mixed)
                  FieldRow(
                    label: 'مبلغ چک',
                    controller: _chqAmount,
                    hint: '۰',
                    suffix: money,
                    keyboardType: TextInputType.number,
                    onChanged: (_) => _touch(),
                  ),
              ],
            ),
          Group(
            children: [
              FieldRow(
                label: 'یادداشت',
                controller: _note,
                hint: 'اختیاری',
                maxLength: 120,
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

Money _wholeRial(Money m) => Money.fromRial(m.rial.round().toBigInt());

enum _LineResult { ok, remove }

/// مقدار و قیمت یک سطر فاکتور.
class _LineEditor extends StatefulWidget {
  const _LineEditor({
    required this.line,
    required this.isNew,
    required this.isSale,
  });
  final _Line line;
  final bool isNew;
  final bool isSale;

  @override
  State<_LineEditor> createState() => _LineEditorState();
}

class _LineEditorState extends State<_LineEditor> {
  late final _qty = TextEditingController(text: widget.line.qty.format());
  final _price = TextEditingController();
  String? _error;
  bool _loaded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loaded) return;
    _loaded = true;
    final unit = AppScope.of(context).profile!.unit;
    if (!widget.line.price.isZero) {
      _price.text = widget.line.price.format(unit: unit, withUnit: false);
    }
  }

  @override
  void dispose() {
    _qty.dispose();
    _price.dispose();
    super.dispose();
  }

  void _done() {
    final unit = AppScope.of(context).profile!.unit;
    final q = Qty.tryParse(_qty.text);
    if (q == null || !q.isPositive) {
      setState(
        () => _error = 'مقدار را درست بنویس؛ بیشتر از صفر، تا سه رقم اعشار.',
      );
      return;
    }
    try {
      widget.line
        ..qty = q
        ..price = readMoney(_price.text, unit, 'قیمت') ?? Money.zero;
      Navigator.of(context).pop(_LineResult.ok);
    } on FormatException catch (e) {
      setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final unit = app.profile!.unit;
    final item = widget.line.item;
    final have = app.ledger.stock(item.id).qty;
    return Scaffold(
      appBar: PageBar(
        actions: [
          if (!widget.isNew)
            TextButton(
              onPressed: () => Navigator.of(context).pop(_LineResult.remove),
              child: Text('حذف', style: T.body.copyWith(color: C.danger)),
            ),
          const SizedBox(width: 8),
        ],
      ),
      body: PageColumn(
        children: [
          LargeTitle(
            item.name,
            subtitle: 'موجودی: ${have.format()} ${item.unit}',
          ),
          Group(
            children: [
              FieldRow(
                label: 'چند ${item.unit}؟',
                controller: _qty,
                suffix: item.unit,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                onChanged: (_) => setState(() => _error = null),
              ),
              FieldRow(
                label: 'هر ${item.unit}',
                controller: _price,
                hint: widget.isSale ? 'قیمت فروش' : 'قیمت خرید',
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
          label: widget.isNew ? 'افزودن' : 'تأیید',
          onPressed: _done,
        ),
      ),
    );
  }
}

/// «درست است؟» — اثر رویداد به زبان روزمره، و دکمه تأیید.
class ConfirmScreen extends StatelessWidget {
  const ConfirmScreen({super.key, required this.draft, required this.preview});
  final EventDraft draft;
  final Preview preview;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final l = app.ledger;
    final unit = app.profile!.unit;
    String m(Money x) => x.format(unit: unit);
    final d = draft;

    final (String? partyId, List<Settlement> payments) = switch (d) {
      InvoiceDraft() => (d.partyId, d.payments),
      ServiceDraft() => (d.partyId, d.payments),
      ReceiveDraft() => (d.partyId, d.payments),
      PayDraft() => (d.partyId, d.payments),
      ExpenseDraft() => (d.partyId, d.payments),
      _ => (null, const <Settlement>[]),
    };
    final party = partyId == null ? null : l.party(partyId).name;
    final isReturn =
        d.kind == LedgerKind.saleReturn || d.kind == LedgerKind.purchaseReturn;
    final incoming =
        d.kind == LedgerKind.sale ||
        d.kind == LedgerKind.service ||
        d.kind == LedgerKind.receive ||
        d.kind == LedgerKind.purchaseReturn;
    final paid = payments.fold(Money.zero, (s, p) => s + p.amount);
    final rest = preview.amount - paid;

    final effects = <(IconData, Color, String)>[
      for (final s in preview.stock)
        (
          s.qty.isNegative ? LucideIcons.packageMinus : LucideIcons.packagePlus,
          C.gray,
          '${Qty.milli(s.qty.milli.abs()).format()} ${s.unit} «${s.itemName}» '
              '${s.qty.isNegative ? 'از انبار کم می‌شود' : 'به انبار اضافه می‌شود'}.',
        ),
      for (final p in payments)
        switch (p) {
          MoneySettlement() => (
            incoming
                ? LucideIcons.banknoteArrowDown
                : LucideIcons.banknoteArrowUp,
            incoming ? C.blue : C.indigo,
            '${m(p.amount)} ${incoming ? 'به' : 'از'} ${l.moneyAccounts().firstWhere((a) => a.id == p.accountId).name} '
                '${incoming ? 'می‌آید' : 'می‌رود'}.',
          ),
          NewCheque() => (
            LucideIcons.scrollText,
            C.gray,
            incoming
                ? 'چک ${m(p.amount)} از $party در دستت می‌ماند تا سررسید ${formatJalali(p.dueDate)}.'
                : 'چک ${m(p.amount)} برای $party ثبت می‌شود، سررسید ${formatJalali(p.dueDate)}.',
          ),
          EndorseCheque() => (
            LucideIcons.scrollText,
            C.gray,
            'چک ${m(p.amount)} به $party داده می‌شود.',
          ),
        },
      if (party != null && d.kind == LedgerKind.receive)
        (LucideIcons.user, C.gray, 'طلب تو از $party ${m(paid)} کم می‌شود.'),
      if (party != null && d.kind == LedgerKind.pay)
        (LucideIcons.user, C.gray, 'بدهی تو به $party ${m(paid)} کم می‌شود.'),
      if (party != null && isReturn && !rest.isZero && !rest.isNegative)
        (
          LucideIcons.user,
          C.gray,
          d.kind == LedgerKind.saleReturn
              ? '${m(rest)} از حساب $party کم می‌شود.'
              : '${m(rest)} از بدهی تو به $party کم می‌شود.',
        ),
      if (party != null &&
          !isReturn &&
          !rest.isZero &&
          !rest.isNegative &&
          d.kind != LedgerKind.receive &&
          d.kind != LedgerKind.pay)
        (
          LucideIcons.user,
          C.gray,
          incoming
              ? '$party ${m(rest)} به تو بدهکار می‌شود.'
              : 'تو ${m(rest)} به $party بدهکار می‌شوی.',
        ),
    ];

    final inv = preview.invoice;
    return Scaffold(
      appBar: PageBar(title: Text(kindLabel(d.kind), style: T.bodyStrong)),
      body: PageColumn(
        children: [
          const LargeTitle(
            'درست است؟',
            subtitle: 'تا تأیید نکنی چیزی ثبت نمی‌شود.',
          ),
          Group(
            children: [
              if (inv != null && (inv.discount > 0 || inv.tax > 0)) ...[
                _sum('جمع کالاها', m(Money.fromRial(inv.gross))),
                if (inv.discount > 0)
                  _sum('تخفیف', m(Money.fromRial(inv.discount))),
                if (inv.tax > 0)
                  _sum('مالیات ارزش افزوده', m(Money.fromRial(inv.tax))),
              ],
              ListRow(
                title: d.kind == LedgerKind.produce
                    ? 'بهای مواد مصرف‌شده'
                    : (inv == null ? 'مبلغ' : 'جمع کل'),
                trailing: Text(m(preview.amount), style: T.title),
              ),
            ],
          ),
          Group(
            header: 'با تأیید تو',
            children: [
              for (final (icon, color, text) in effects)
                ListRow(title: text, leading: IconBadge(icon, color)),
            ],
          ),
          if (preview.warnings.isNotEmpty)
            Group(
              header: 'حواست باشد',
              children: [
                for (final w in preview.warnings)
                  ListRow(
                    title: w,
                    leading: const IconBadge(
                      LucideIcons.triangleAlert,
                      C.danger,
                    ),
                  ),
              ],
            ),
        ],
      ),
      bottomNavigationBar: BottomAction(
        child: PrimaryButton(
          label: preview.warnings.isEmpty ? 'تأیید و ثبت' : 'با این حال ثبت کن',
          icon: LucideIcons.check,
          onPressed: () {
            try {
              l.post(d);
              app.ledgerChanged();
              showNote(context, '«${kindLabel(d.kind)}» ثبت شد.');
              Navigator.of(context).popUntil((r) => r.isFirst);
            } on LedgerException catch (e) {
              showNote(context, e.message);
            }
          },
        ),
      ),
    );
  }

  static Widget _sum(String title, String value) => ListRow(
    title: title,
    trailing: Text(value, style: T.body.copyWith(color: C.secondary)),
  );
}
