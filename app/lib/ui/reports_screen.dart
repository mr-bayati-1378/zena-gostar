/// گزارش‌ها به زبان ساده: چقدر سود کردم، الان چه دارم، چه کسی بدهکار است.
/// حالت حسابدار همین عددها را به شکل تراز آزمایشی و ترازنامه نشان می‌دهد.
library;

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../core/digits.dart';
import '../core/money.dart';
import '../ledger/chart.dart';
import '../ledger/export.dart';
import '../ledger/ledger.dart';
import 'files.dart';
import 'parties_screen.dart';
import 'theme.dart';
import 'visuals.dart';
import 'widgets.dart';

Money _abs(Money m) => m.isNegative ? Money.zero - m : m;

class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key, this.now});
  final DateTime? now;

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  StatementRange _range = StatementRange.thisMonth;
  DateTime? _from, _to;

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

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final l = app.ledger;
    final profile = app.profile!;
    final unit = profile.unit;
    final (from, to) = rangeBounds(_range, _from, _to, now: widget.now);
    final inc = l.incomeStatement(from: from, to: to);
    final profit = inc.netProfit;
    final (owed, owe) = l.partyTotals();
    final stockValue = l.balance(SysAccount.inventory);
    final chequesIn =
        l.balance(SysAccount.notesReceivable) +
        l.balance(SysAccount.chequesInCollection);
    final chequesOut = l.balance(SysAccount.notesPayable);
    String m(Money x) => x.format(unit: unit);
    Widget v(Money x, {bool minus = false}) => Text(
      x.isZero
          ? '۰'
          : '${minus ? 'منهای ' : ''}${_abs(x).format(unit: unit, withUnit: false)}',
      style: T.amount.copyWith(color: C.secondary),
    );
    final expenses = inc.expenses.entries.where((e) => !e.value.isZero).toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    return Scaffold(
      appBar: const PageBar(),
      body: PageColumn(
        children: [
          const LargeTitle('گزارش‌ها'),
          Group(
            header: 'سود و زیان',
            footer: 'سود یعنی فروش، منهای پولی که بابت همان جنس‌ها داده بودی، منهای خرج‌ها.',
            children: [
              ListRow(
                title: 'بازه',
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      rangeLabel(_range, _from, _to),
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
              ListRow(title: 'فروش', trailing: v(inc.netSales)),
              if (!inc.serviceIncome.isZero)
                ListRow(
                  title: 'درآمد کار و خدمت',
                  trailing: v(inc.serviceIncome),
                ),
              if (!inc.otherIncome.isZero)
                ListRow(title: 'درآمدهای دیگر', trailing: v(inc.otherIncome)),
              if (!inc.costOfSales.isZero)
                ListRow(
                  title: 'خرید جنس‌های فروخته‌شده',
                  trailing: v(inc.costOfSales, minus: true),
                ),
              for (final e in expenses)
                ListRow(title: e.key, trailing: v(e.value, minus: true)),
              ListRow(
                title: profit.isNegative ? 'ضرر' : 'سود',
                titleStyle: T.bodyStrong,
                trailing: Text(
                  m(_abs(profit)),
                  style: T.title.copyWith(
                    color: profit.isNegative ? C.danger : C.label,
                  ),
                ),
              ),
            ],
          ),
          Group(
            header: 'الان چه داری',
            children: [
              for (final a in l.moneyAccounts())
                ListRow(title: a.name, trailing: v(l.balanceOf(a.id))),
              if (needsStock(profile.capabilities))
                ListRow(title: 'ارزش جنس‌های انبار', trailing: v(stockValue)),
              ListRow(title: 'طلب تو از دیگران', trailing: v(owed)),
              if (!chequesIn.isZero)
                ListRow(
                  title: 'چک‌هایی که گرفته‌ای و هنوز پاس نشده',
                  trailing: v(chequesIn),
                ),
            ],
          ),
          Group(
            header: 'چه بدهکاری',
            children: [
              ListRow(title: 'بدهی تو به دیگران', trailing: v(owe)),
              if (!chequesOut.isZero)
                ListRow(
                  title: 'چک‌هایی که داده‌ای و هنوز پاس نشده',
                  trailing: v(chequesOut),
                ),
            ],
          ),
          if (l.accountantMode)
            Group(
              header: 'حالت حسابدار',
              children: [
                ListRow(
                  title: 'تراز آزمایشی و ترازنامه',
                  leading: const IconBadge(LucideIcons.bookOpen, C.gray),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => AccountantScreen(from: from, to: to),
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

/// تراز آزمایشی، ترازنامه و مالیات — برای حسابدار.
class AccountantScreen extends StatelessWidget {
  const AccountantScreen({super.key, this.from, this.to});
  final DateTime? from, to;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final l = app.ledger;
    final unit = app.profile!.unit;
    final tb = l.trialBalance(from: from, to: to);
    final bs = l.balanceSheet(asOf: to);
    final vat = l.vatReport(from: from, to: to);
    final problems = l.verify();
    String n(Money x) => x.isZero ? '' : x.format(unit: unit, withUnit: false);
    Widget v(Money x) => Text(
      x.format(unit: unit),
      style: T.amount.copyWith(color: C.secondary),
    );
    final rows = tb.rows
        .where((r) => !r.debit.isZero || !r.credit.isZero)
        .toList();

    return Scaffold(
      appBar: PageBar(title: Text('حالت حسابدار', style: T.bodyStrong)),
      body: PageColumn(
        children: [
          const SizedBox(height: 12),
          Group(
            children: [
              ListRow(
                title: problems.isEmpty
                    ? 'دفترها تراز و سالم‌اند'
                    : problems.first,
                subtitle: problems.isEmpty
                    ? 'تراز، انبار و چک‌ها با حساب‌ها می‌خوانند.'
                    : null,
                leading: IconBadge(
                  problems.isEmpty
                      ? LucideIcons.check
                      : LucideIcons.triangleAlert,
                  problems.isEmpty ? C.green : C.danger,
                ),
              ),
            ],
          ),
          Group(
            header: 'تراز آزمایشی (گردش حساب‌ها)',
            children: [
              for (final r in rows)
                Padding(
                  padding: EdgeInsetsDirectional.only(
                    start: 14.0 + r.level * 12,
                    end: 14,
                    top: 9,
                    bottom: 9,
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              r.name,
                              style: r.level == 0 ? T.bodyStrong : T.body,
                            ),
                            Text('کد ${toFaDigits(r.code)}', style: T.footnote),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          if (!r.debit.isZero)
                            Text('بدهکار ${n(r.debit)}', style: T.amount),
                          if (!r.credit.isZero)
                            Text(
                              'بستانکار ${n(r.credit)}',
                              style: T.amount.copyWith(color: C.secondary),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ListRow(
                title: 'جمع بدهکار',
                titleStyle: T.bodyStrong,
                trailing: v(tb.totalDebit),
              ),
              ListRow(
                title: 'جمع بستانکار',
                titleStyle: T.bodyStrong,
                trailing: v(tb.totalCredit),
              ),
            ],
          ),
          Group(
            header: 'ترازنامه',
            children: [
              ListRow(title: 'دارایی‌ها', trailing: v(bs.assets)),
              ListRow(title: 'بدهی‌ها', trailing: v(bs.liabilities)),
              ListRow(title: 'سرمایه', trailing: v(bs.equity)),
              ListRow(title: 'سود (زیان) دوره', trailing: v(bs.currentProfit)),
            ],
          ),
          if (l.vatEnabled || !vat.output.isZero || !vat.input.isZero)
            Group(
              header: 'مالیات ارزش افزوده',
              children: [
                ListRow(title: 'گرفته‌شده در فروش', trailing: v(vat.output)),
                ListRow(title: 'پرداخت‌شده در خرید', trailing: v(vat.input)),
                ListRow(
                  title: vat.payable.isNegative
                      ? 'طلب از اداره مالیات'
                      : 'قابل پرداخت',
                  titleStyle: T.bodyStrong,
                  trailing: v(_abs(vat.payable)),
                ),
              ],
            ),
          Group(
            children: [
              ListRow(
                title: 'گرفتن فایل تراز آزمایشی',
                leading: const IconBadge(LucideIcons.fileDown, C.gray),
                showChevron: false,
                onTap: () async {
                  try {
                    final path = await saveTextFile(
                      'تراز آزمایشی.csv',
                      trialBalanceCsv(l, from: from, to: to),
                    );
                    if (path != null && context.mounted) {
                      showNote(context, 'فایل تراز ساخته شد.');
                    }
                  } on Exception catch (e) {
                    if (context.mounted) {
                      showNote(context, 'ذخیره فایل نشد: $e');
                    }
                  }
                },
              ),
            ],
          ),
        ],
      ),
    );
  }
}
