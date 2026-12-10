/// طرف حساب‌ها: چه کسی بدهکار است، به چه کسی بدهکاریم؛ ریز حساب هر نفر در
/// هر بازه تاریخ، خروجی فایل، و مغایرت‌گیری با صورتحسابی که خود او داده.
library;

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../assistant/assistant.dart';
import '../core/business.dart';
import '../core/digits.dart';
import '../core/jalali.dart';
import '../core/money.dart';
import '../ledger/drafts.dart';
import '../ledger/export.dart';
import '../ledger/ledger.dart';
import 'common.dart';
import 'event_flow.dart';
import 'events_screen.dart';
import 'files.dart';
import 'pickers.dart';
import 'theme.dart';
import 'widgets.dart';

Money _abs(Money m) => m.isNegative ? Money.zero - m : m;

class PartiesScreen extends StatefulWidget {
  const PartiesScreen({super.key});

  @override
  State<PartiesScreen> createState() => _PartiesScreenState();
}

class _PartiesScreenState extends State<PartiesScreen> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _open(String id) => Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => PartyScreen(partyId: id)));

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final l = app.ledger;
    final unit = app.profile!.unit;
    final balances = l.partyBalances();
    final all = l.parties();
    final shown = l.parties(query: _search.text);
    final (owed, owe) = l.partyTotals();

    Widget row(PartyInfo p) {
      final b = balances[p.id] ?? Money.zero;
      return ListRow(
        title: p.name,
        subtitle: b.isZero
            ? 'حساب صاف است'
            : (b.isNegative ? 'به او بدهکاری' : 'از او طلب داری'),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!b.isZero)
              Text(
                _abs(b).format(unit: unit, withUnit: false),
                style: T.amount.copyWith(
                  color: b.isNegative ? C.danger : C.label,
                ),
              ),
            const SizedBox(width: 6),
            const Icon(LucideIcons.chevronLeft, size: 20, color: C.tertiary),
          ],
        ),
        onTap: () => _open(p.id),
      );
    }

    return Scaffold(
      appBar: const PageBar(),
      body: PageColumn(
        children: [
          const LargeTitle('طرف حساب‌ها'),
          if (all.isEmpty)
            const Group(
              footer:
                  'مشتری‌ها و فروشنده‌هایت این‌جا می‌آیند. هر وقت نسیه بدهی یا بگیری، '
                  'حسابش خودکار نگه داشته می‌شود.',
              children: [
                ListRow(
                  title: 'هنوز کسی را اضافه نکرده‌ای',
                  leading: IconBadge(LucideIcons.users, C.gray),
                ),
              ],
            )
          else ...[
            Group(
              children: [
                ListRow(
                  title: 'طلب تو از دیگران',
                  trailing: Text(owed.format(unit: unit), style: T.bodyStrong),
                ),
                ListRow(
                  title: 'بدهی تو به دیگران',
                  trailing: Text(
                    owe.format(unit: unit),
                    style: T.bodyStrong.copyWith(
                      color: owe.isZero ? C.label : C.danger,
                    ),
                  ),
                ),
              ],
            ),
            SearchBox(
              controller: _search,
              hint: 'جست‌وجوی اسم یا موبایل',
              onChanged: () => setState(() {}),
            ),
            Group(
              children: [
                if (shown.isEmpty)
                  const ListRow(title: 'کسی با این اسم پیدا نشد')
                else
                  for (final p in shown) row(p),
              ],
            ),
          ],
        ],
      ),
      bottomNavigationBar: BottomAction(
        child: PrimaryButton(
          label: 'طرف حساب تازه',
          icon: LucideIcons.userPlus,
          onPressed: () async {
            final id = await Navigator.of(context).push<String>(
              MaterialPageRoute(builder: (_) => const PartyForm()),
            );
            if (id != null && mounted) _open(id);
          },
        ),
      ),
    );
  }
}

/// بازه تاریخ ریز حساب.
enum StatementRange {
  all('از اول'),
  thisMonth('این ماه'),
  lastMonth('ماه قبل'),
  thisYear('امسال'),
  custom('تاریخ دلخواه');

  const StatementRange(this.label);
  final String label;
}

/// مرز بازه: [from] شامل، [to] انحصاری.
(DateTime?, DateTime?) rangeBounds(
  StatementRange range,
  DateTime? from,
  DateTime? to, {
  DateTime? now,
}) {
  final n = now ?? DateTime.now();
  return switch (range) {
    StatementRange.all => (null, null),
    StatementRange.thisMonth => (
      jalaliMonthStart(n),
      jalaliMonthStart(n, offset: 1),
    ),
    StatementRange.lastMonth => (
      jalaliMonthStart(n, offset: -1),
      jalaliMonthStart(n),
    ),
    StatementRange.thisYear => (
      jalaliYearStart(n),
      jalaliYearStart(n, offset: 1),
    ),
    StatementRange.custom => (from, to?.add(const Duration(days: 1))),
  };
}

String rangeLabel(StatementRange range, DateTime? from, DateTime? to) =>
    range != StatementRange.custom
    ? range.label
    : '${from == null ? 'اول' : formatJalaliShort(from)} تا ${to == null ? 'امروز' : formatJalaliShort(to)}';

class PartyScreen extends StatefulWidget {
  const PartyScreen({super.key, required this.partyId});
  final String partyId;

  @override
  State<PartyScreen> createState() => _PartyScreenState();
}

class _PartyScreenState extends State<PartyScreen> {
  StatementRange _range = StatementRange.all;
  DateTime? _from, _to;

  (DateTime?, DateTime?) _bounds() => rangeBounds(_range, _from, _to);

  String get _rangeLabel => rangeLabel(_range, _from, _to);

  Future<void> _pickRange() async {
    final r = await Navigator.of(context)
        .push<(StatementRange, DateTime?, DateTime?)>(
          MaterialPageRoute(
            builder: (_) => RangePicker(range: _range, from: _from, to: _to),
          ),
        );
    if (r != null) {
      setState(() {
        _range = r.$1;
        _from = r.$2;
        _to = r.$3;
      });
    }
  }

  void _flow(LedgerKind kind) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => EventFlow(kind: kind, partyId: widget.partyId),
    ),
  );

  Future<void> _export() async {
    final app = AppScope.of(context);
    final (from, to) = _bounds();
    final p = app.ledger.party(widget.partyId);
    try {
      final path = await saveTextFile(
        'صورتحساب ${p.name}.csv',
        partyStatementCsv(app.ledger, widget.partyId, from: from, to: to),
      );
      if (path != null && mounted) showNote(context, 'فایل صورتحساب ساخته شد.');
    } on Exception catch (e) {
      if (mounted) showNote(context, 'ذخیره فایل نشد: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final l = app.ledger;
    final profile = app.profile!;
    final unit = profile.unit;
    final p = l.party(widget.partyId);
    final balance = l.partyBalance(widget.partyId);
    final (from, to) = _bounds();
    final statement = l
        .partyStatement(widget.partyId, from: from, to: to)
        .reversed
        .toList();
    final openCheques = l
        .cheques(
          partyId: widget.partyId,
          statuses: {'inHand', 'deposited', 'issued'},
        )
        .where((c) => c.partyId == widget.partyId)
        .toList();
    String m(Money x) => x.format(unit: unit);

    return Scaffold(
      appBar: PageBar(
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<String>(
                builder: (_) => PartyForm(partyId: widget.partyId),
              ),
            ),
            child: Text('ویرایش', style: T.body.copyWith(color: C.tint)),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: PageColumn(
        children: [
          LargeTitle(
            p.name,
            subtitle: p.phone == null ? null : toFaDigits(p.phone!),
          ),
          Group(
            footer: openCheques.isEmpty ? null : 'چک تا وقتی پاس نشده جدا نشان داده می‌شود؛ اگر برگشت بخورد، دوباره به حساب برمی‌گردد.',
            children: [
              ListRow(
                title: balance.isZero
                    ? 'حساب صاف است'
                    : (balance.isNegative ? 'به او بدهکاری' : 'از او طلب داری'),
                trailing: balance.isZero
                    ? null
                    : Text(
                        m(_abs(balance)),
                        style: T.title.copyWith(
                          color: balance.isNegative ? C.danger : C.label,
                        ),
                      ),
              ),
              for (final c in openCheques)
                ListRow(
                  title: c.incoming
                      ? 'چک او، ${chequeEveryday(c.status)}'
                      : 'چک تو، هنوز پاس نشده',
                  subtitle: 'سررسید ${formatJalali(c.dueDate)}، بانک ${c.bank}',
                  trailing: Text(
                    c.amount.format(unit: unit, withUnit: false),
                    style: T.amount,
                  ),
                ),
            ],
          ),
          Group(
            children: [
              ListRow(
                title: 'پول گرفتم از او',
                leading: IconBadge(
                  kindIcon(LedgerKind.receive),
                  kindColor(LedgerKind.receive),
                ),
                onTap: () => _flow(LedgerKind.receive),
              ),
              ListRow(
                title: 'پول دادم به او',
                leading: IconBadge(
                  kindIcon(LedgerKind.pay),
                  kindColor(LedgerKind.pay),
                ),
                onTap: () => _flow(LedgerKind.pay),
              ),
              if (profile.has(Capability.inventory)) ...[
                ListRow(
                  title: 'فروختم به او',
                  leading: IconBadge(
                    kindIcon(LedgerKind.sale),
                    kindColor(LedgerKind.sale),
                  ),
                  onTap: () => _flow(LedgerKind.sale),
                ),
                ListRow(
                  title: 'خریدم از او',
                  leading: IconBadge(
                    kindIcon(LedgerKind.purchase),
                    kindColor(LedgerKind.purchase),
                  ),
                  onTap: () => _flow(LedgerKind.purchase),
                ),
              ],
            ],
          ),
          Group(
            header: 'ریز حساب',
            children: [
              ListRow(
                title: 'بازه',
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _rangeLabel,
                      style: T.body.copyWith(color: C.secondary),
                    ),
                    const SizedBox(width: 6),
                    const Icon(
                      LucideIcons.chevronLeft,
                      size: 20,
                      color: C.tertiary,
                    ),
                  ],
                ),
                onTap: _pickRange,
              ),
              if (statement.isEmpty)
                const ListRow(title: 'در این بازه حسابی ثبت نشده')
              else
                for (final e in statement)
                  ListRow(
                    title: kindLabel(e.kind),
                    subtitle: formatJalali(e.date.toLocal()),
                    trailing: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          '${e.debit.isZero ? 'کم شد' : 'اضافه شد'} ${(e.debit.isZero ? e.credit : e.debit).format(unit: unit, withUnit: false)}',
                          style: T.body,
                        ),
                        Text(
                          e.balance.isZero
                              ? 'صاف'
                              : '${e.balance.isNegative ? 'بدهی تو' : 'طلب تو'} ${_abs(e.balance).format(unit: unit, withUnit: false)}',
                          style: T.footnote,
                        ),
                      ],
                    ),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => EventScreen(eventId: e.eventId),
                      ),
                    ),
                  ),
            ],
          ),
          Group(
            footer:
                'فایلی که او از دفتر خودش می‌دهد (اکسل/CSV) را بده؛ سطر به سطر با حساب تو '
                'مقایسه می‌شود و فرق‌ها را نشانت می‌دهیم.',
            children: [
              ListRow(
                title: 'گرفتن فایل صورتحساب',
                subtitle: 'همین بازه، برای اکسل',
                leading: const IconBadge(LucideIcons.fileDown, C.gray),
                onTap: _export,
                showChevron: false,
              ),
              ListRow(
                title: 'مغایرت‌گیری با صورتحساب او',
                leading: const IconBadge(LucideIcons.scale, C.teal),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => ReconcileScreen(
                      partyId: widget.partyId,
                      from: from,
                      to: to,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class RangePicker extends StatefulWidget {
  const RangePicker({super.key, required this.range, this.from, this.to});
  final StatementRange range;
  final DateTime? from, to;

  @override
  State<RangePicker> createState() => RangePickerState();
}

class RangePickerState extends State<RangePicker> {
  late StatementRange _range = widget.range;
  late final _from = TextEditingController(
    text: widget.from == null ? '' : formatJalaliShort(widget.from!),
  );
  late final _to = TextEditingController(
    text: widget.to == null ? '' : formatJalaliShort(widget.to!),
  );
  String? _error;

  @override
  void dispose() {
    _from.dispose();
    _to.dispose();
    super.dispose();
  }

  void _done() {
    final from = _from.text.trim().isEmpty ? null : readJalali(_from.text);
    final to = _to.text.trim().isEmpty ? null : readJalali(_to.text);
    if ((_from.text.trim().isNotEmpty && from == null) ||
        (_to.text.trim().isNotEmpty && to == null)) {
      setState(() => _error = 'تاریخ را مثل ۱۴۰۵/۰۹/۰۱ بنویس.');
      return;
    }
    if (from != null && to != null && to.isBefore(from)) {
      setState(() => _error = 'تاریخ پایان قبل از تاریخ شروع است.');
      return;
    }
    Navigator.of(context).pop((StatementRange.custom, from, to));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: PageBar(title: Text('بازه', style: T.bodyStrong)),
    body: PageColumn(
      children: [
        const SizedBox(height: 12),
        Group(
          children: [
            for (final r in StatementRange.values)
              ChoiceRow(
                title: r.label,
                selected: r == _range,
                onTap: () => r == StatementRange.custom
                    ? setState(() => _range = r)
                    : Navigator.of(context).pop((r, null, null)),
              ),
          ],
        ),
        if (_range == StatementRange.custom) ...[
          Group(
            footer: 'هر کدام را خالی بگذاری یعنی بدون محدودیت.',
            children: [
              FieldRow(
                label: 'از تاریخ',
                controller: _from,
                hint: '۱۴۰۵/۰۱/۰۱',
                keyboardType: TextInputType.datetime,
                maxLength: 10,
                onChanged: (_) => setState(() => _error = null),
              ),
              FieldRow(
                label: 'تا تاریخ',
                controller: _to,
                hint: 'امروز',
                keyboardType: TextInputType.datetime,
                maxLength: 10,
                onChanged: (_) => setState(() => _error = null),
              ),
            ],
          ),
          if (_error != null) ErrorNote(_error!),
        ],
      ],
    ),
    bottomNavigationBar: _range == StatementRange.custom
        ? BottomAction(
            child: PrimaryButton(label: 'نمایش', onPressed: _done),
          )
        : null,
  );
}

/// مغایرت‌گیری با صورتحساب طرف حساب.
class ReconcileScreen extends StatefulWidget {
  const ReconcileScreen({
    super.key,
    required this.partyId,
    this.from,
    this.to,
    this.initialTheirs,
  });
  final String partyId;
  final DateTime? from, to;

  /// برای تست، یا وقتی دستیار هوشمند فایل را از قبل خوانده.
  final List<CounterpartEntry>? initialTheirs;

  @override
  State<ReconcileScreen> createState() => _ReconcileScreenState();
}

class _ReconcileScreenState extends State<ReconcileScreen> {
  late List<CounterpartEntry>? _theirs = widget.initialTheirs;
  String? _error;

  bool _reading = false;

  /// عکس یا PDF صورتحساب را دستیار روی سرور می‌خواند؛ مقایسه همین‌جا و قطعی است.
  Future<void> _scan() async {
    final assistant = AppScope.of(context).assistant;
    if (assistant == null) {
      setState(
        () => _error =
            'خواندن عکس و PDF با دستیار است و سرور می‌خواهد. همگام‌سازی را در تنظیمات روشن کن، '
            'یا فایل اکسل/CSV بده.',
      );
      return;
    }
    try {
      final picked = await pickStatementScan();
      if (picked == null) return;
      setState(() {
        _reading = true;
        _error = null;
      });
      final rows = await assistant.statement(picked.$2, picked.$1);
      if (!mounted) return;
      setState(() {
        if (rows.isEmpty) {
          _error = 'سطری در این فایل پیدا نشد. عکس واضح‌تری بده.';
        } else {
          _theirs = rows;
        }
      });
    } on AssistantException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } on Exception catch (e) {
      if (mounted) setState(() => _error = 'فایل باز نشد: $e');
    } finally {
      if (mounted) setState(() => _reading = false);
    }
  }

  Future<void> _pick() async {
    try {
      final text = await pickTextFile();
      if (text == null) return;
      final rows = parseCounterpartCsv(text);
      setState(() {
        _theirs = rows;
        _error = null;
      });
    } on FormatException catch (e) {
      setState(() => _error = e.message);
    } on Exception catch (e) {
      setState(() => _error = 'فایل باز نشد: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final l = app.ledger;
    final unit = app.profile!.unit;
    final p = l.party(widget.partyId);
    String m(Money x) => _abs(x).format(unit: unit);
    String d(DateTime x) => formatJalali(x.toLocal());
    String side(Money x) =>
        x.isZero ? 'صاف' : (x.isNegative ? 'تو بدهکاری' : 'او بدهکار است');
    final r = _theirs == null
        ? null
        : l.reconcileParty(
            widget.partyId,
            _theirs!,
            from: widget.from,
            to: widget.to,
          );

    return Scaffold(
      appBar: PageBar(title: Text('مغایرت‌گیری', style: T.bodyStrong)),
      body: PageColumn(
        children: [
          LargeTitle(
            p.name,
            subtitle: r == null ? 'حساب تو با حساب او یکی است؟' : null,
          ),
          if (r == null) ...[
            Group(
              footer:
                  'فایل باید ستون «تاریخ» و «بدهکار/بستانکار» (یا «مبلغ») داشته باشد. '
                  'تاریخ شمسی و رقم فارسی هم خوانده می‌شود.',
              children: [
                ListRow(
                  title: 'انتخاب فایل صورتحساب او',
                  subtitle: 'خروجی اکسل یا CSV از نرم‌افزار او',
                  leading: const IconBadge(LucideIcons.fileUp, C.tint),
                  onTap: _pick,
                ),
                ListRow(
                  title: _reading
                      ? 'دارم صورتحساب را می‌خوانم…'
                      : 'عکس یا PDF صورتحساب او',
                  subtitle:
                      'دستیار سطرهایش را می‌خواند؛ قبل از مقایسه نگاهشان کن',
                  leading: const IconBadge(LucideIcons.scanText, C.gray),
                  onTap: _reading ? null : _scan,
                ),
              ],
            ),
            if (_error != null) ErrorNote(_error!),
          ] else ...[
            Group(
              children: [
                ListRow(
                  title: 'در دفتر تو',
                  subtitle: side(r.ourBalance),
                  trailing: r.ourBalance.isZero
                      ? null
                      : Text(m(r.ourBalance), style: T.amount),
                ),
                ListRow(
                  title: 'در صورتحساب او',
                  subtitle: side(r.theirBalance),
                  trailing: r.theirBalance.isZero
                      ? null
                      : Text(m(r.theirBalance), style: T.amount),
                ),
                ListRow(
                  title: r.agrees ? 'حساب‌ها یکی است' : 'اختلاف',
                  leading: IconBadge(
                    r.agrees ? LucideIcons.check : LucideIcons.triangleAlert,
                    r.agrees ? C.green : C.danger,
                  ),
                  trailing: r.difference.isZero
                      ? null
                      : Text(m(r.difference), style: T.title),
                ),
              ],
            ),
            if (r.amountMismatch.isNotEmpty)
              Group(
                header: 'مبلغ فرق دارد',
                children: [
                  for (final (o, t) in r.amountMismatch)
                    ListRow(
                      title: '${kindLabel(o.kind)}، ${d(o.date)}',
                      subtitle:
                          'تو: ${m(o.debit - o.credit)}، او: ${m(t.amount)}${t.ref == null ? '' : ' (${t.ref})'}',
                      leading: const IconBadge(
                        LucideIcons.triangleAlert,
                        C.orange,
                      ),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => EventScreen(eventId: o.eventId),
                        ),
                      ),
                    ),
                ],
              ),
            if (r.onlyOurs.isNotEmpty)
              Group(
                header: 'فقط در دفتر تو هست',
                footer: 'او این‌ها را ثبت نکرده.',
                children: [
                  for (final o in r.onlyOurs)
                    ListRow(
                      title: '${kindLabel(o.kind)}، ${d(o.date)}',
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(m(o.debit - o.credit), style: T.amount),
                          const SizedBox(width: 6),
                          const Icon(
                            LucideIcons.chevronLeft,
                            size: 20,
                            color: C.tertiary,
                          ),
                        ],
                      ),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => EventScreen(eventId: o.eventId),
                        ),
                      ),
                    ),
                ],
              ),
            if (r.onlyTheirs.isNotEmpty)
              Group(
                header: 'فقط در صورتحساب او هست',
                footer: 'این‌ها در دفتر تو نیست؛ شاید ثبتش جا افتاده.',
                children: [
                  for (final t in r.onlyTheirs)
                    ListRow(
                      title:
                          t.ref ??
                          (t.amount.isNegative
                              ? 'پرداخت او / خرید تو'
                              : 'خرید او / پرداخت تو'),
                      subtitle: d(t.date),
                      trailing: Text(m(t.amount), style: T.amount),
                    ),
                ],
              ),
            Group(
              children: [
                ListRow(
                  title: '${toFaDigits('${r.matched.length}')} سطر یکسان بود',
                  leading: const IconBadge(LucideIcons.check, C.gray),
                ),
                ListRow(
                  title: 'گرفتن فایل نتیجه',
                  leading: const IconBadge(LucideIcons.fileDown, C.gray),
                  showChevron: false,
                  onTap: () async {
                    try {
                      final path = await saveTextFile(
                        'مغایرت ${p.name}.csv',
                        reconciliationCsv(l, widget.partyId, r),
                      );
                      if (path != null && context.mounted) {
                        showNote(context, 'فایل مغایرت ساخته شد.');
                      }
                    } on Exception catch (e) {
                      if (context.mounted) {
                        showNote(context, 'ذخیره فایل نشد: $e');
                      }
                    }
                  },
                ),
                ListRow(
                  title: 'فایل دیگری انتخاب کن',
                  leading: const IconBadge(LucideIcons.fileUp, C.gray),
                  showChevron: false,
                  onTap: _pick,
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
