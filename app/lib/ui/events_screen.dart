/// جزئیات یک رویداد ثبت‌شده و برگرداندن آن. رویداد هیچ‌وقت پاک نمی‌شود؛
/// «برگرداندن» یک رویداد معکوس ثبت می‌کند و هر دو در تاریخچه می‌مانند.
library;

import 'more_events.dart';

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../core/digits.dart';
import '../core/jalali.dart';
import '../core/money.dart';
import '../ledger/drafts.dart';
import '../ledger/ledger.dart';
import 'common.dart';
import 'theme.dart';
import 'widgets.dart';

/// یک سطر رویداد برای فهرست‌ها (صفحه اصلی، صفحه طرف حساب).
class EventRow extends StatelessWidget {
  const EventRow(this.event, {super.key, this.showDate = false});
  final EventInfo event;
  final bool showDate;

  @override
  Widget build(BuildContext context) {
    final unit = AppScope.of(context).profile!.unit;
    final e = event;
    final dead = e.isReversed || e.isReversal;
    final time = e.date.toLocal();
    final sub = [
      if (e.isReversal) 'برگردانده شد',
      if (e.isReversed) 'باطل شده',
      ?e.partyName,
      if (showDate)
        formatJalali(time)
      else
        toFaDigits('${time.hour}:${time.minute.toString().padLeft(2, '0')}'),
    ].join('، ');
    return ListRow(
      title: kindLabel(e.kind),
      subtitle: sub,
      titleStyle: dead ? T.body.copyWith(color: C.secondary) : null,
      leading: IconBadge(
        kindIcon(e.kind),
        dead ? C.tertiary : kindColor(e.kind),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            e.amount.format(unit: unit, withUnit: false),
            style: T.amount.copyWith(
              color: dead ? C.secondary : C.label,
              decoration: e.isReversed ? TextDecoration.lineThrough : null,
            ),
          ),
          const SizedBox(width: 6),
          const Icon(LucideIcons.chevronLeft, size: 20, color: C.tertiary),
        ],
      ),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => EventScreen(eventId: e.id)),
      ),
    );
  }
}

class EventScreen extends StatelessWidget {
  const EventScreen({super.key, required this.eventId});
  final String eventId;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final l = app.ledger;
    final unit = app.profile!.unit;
    final e = l.event(eventId);
    final lines = l.eventLines(eventId);
    String m(Money x) => x.format(unit: unit);
    Widget v(String s) => Text(s, style: T.body.copyWith(color: C.secondary));
    final isInvoice = lines.isNotEmpty && !e.gross.isZero;
    final rest = e.amount - e.paid;
    final canReverse = !e.isReversed && !e.isReversal;

    return Scaffold(
      appBar: const PageBar(),
      body: PageColumn(
        children: [
          LargeTitle(
            kindLabel(e.kind),
            subtitle: [
              formatJalaliWithWeekday(e.date.toLocal()),
              if (e.seq != null) 'شماره ${toFaDigits('${e.seq}')}',
            ].join('، '),
          ),
          if (e.isReversed || e.isReversal)
            Group(
              children: [
                ListRow(
                  title: e.isReversed
                      ? 'این رویداد برگردانده شده و دیگر اثری ندارد.'
                      : 'این، برگرداندنِ یک رویداد قبلی است.',
                  leading: const IconBadge(LucideIcons.undo2, C.gray),
                ),
              ],
            ),
          Group(
            children: [
              if (e.partyName != null)
                ListRow(title: 'طرف حساب', trailing: v(e.partyName!)),
              if (isInvoice && (!e.discount.isZero || !e.tax.isZero)) ...[
                ListRow(title: 'جمع کالاها', trailing: v(m(e.gross))),
                if (!e.discount.isZero)
                  ListRow(title: 'تخفیف', trailing: v(m(e.discount))),
                if (!e.tax.isZero)
                  ListRow(title: 'مالیات ارزش افزوده', trailing: v(m(e.tax))),
              ],
              ListRow(
                title: 'مبلغ',
                trailing: Text(m(e.amount), style: T.title),
              ),
              if (isInvoice || e.kind == LedgerKind.service) ...[
                ListRow(title: 'پرداخت‌شده', trailing: v(m(e.paid))),
                if (!rest.isZero) ListRow(title: 'نسیه', trailing: v(m(rest))),
              ],
              if (e.note != null) ListRow(title: 'یادداشت', subtitle: e.note),
              if (e.source != DraftSource.user)
                ListRow(
                  title: 'پیش‌نویس از',
                  trailing: v(
                    e.source == DraftSource.ai ? 'دستیار هوشمند' : 'عکس فاکتور',
                  ),
                ),
            ],
          ),
          if (lines.isNotEmpty)
            Group(
              header: 'کالاها',
              children: [
                for (final x in lines)
                  ListRow(
                    title: x.itemName,
                    subtitle: x.unitPrice.isZero
                        ? '${x.qty.format()} ${x.unit}'
                        : '${x.qty.format()} ${x.unit} × ${m(x.unitPrice)}',
                    trailing: x.net.isZero
                        ? null
                        : Text(
                            x.net.format(unit: unit, withUnit: false),
                            style: T.amount,
                          ),
                  ),
              ],
            ),
          if (canReverse &&
              lines.isNotEmpty &&
              (e.kind == LedgerKind.sale || e.kind == LedgerKind.purchase))
            Group(
              children: [
                ListRow(
                  title: e.kind == LedgerKind.sale
                      ? 'مشتری جنس را پس آورد'
                      : 'جنس را پس دادم',
                  subtitle: 'همه یا بخشی از این فاکتور',
                  leading: const IconBadge(LucideIcons.packageOpen, C.gray),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => ReturnScreen(eventId: e.id),
                    ),
                  ),
                ),
              ],
            ),
          if (canReverse)
            Group(
              footer:
                  'اشتباه ثبت شده؟ برگرداندن، همه اثرهایش (انبار، پول، حساب طرف) را خنثی می‌کند. '
                  'خود رویداد در تاریخچه می‌ماند.',
              children: [
                ListRow(
                  title: 'برگرداندن این رویداد',
                  titleStyle: T.body.copyWith(color: C.danger),
                  leading: const IconBadge(LucideIcons.undo2, C.danger),
                  showChevron: false,
                  onTap: () => _confirmReverse(context, e),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Future<void> _confirmReverse(BuildContext context, EventInfo e) async {
    final app = AppScope.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('برگرداندن «${kindLabel(e.kind)}»؟', style: T.title),
        content: Text(
          'اثر این رویداد روی انبار، پول و حساب‌ها خنثی می‌شود.',
          style: T.body,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(c).pop(false),
            child: Text('نه، بماند', style: T.body.copyWith(color: C.tint)),
          ),
          TextButton(
            onPressed: () => Navigator.of(c).pop(true),
            child: Text(
              'برگردان',
              style: T.bodyStrong.copyWith(color: C.danger),
            ),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    try {
      final r = app.ledger.reverse(e.id);
      app.ledgerChanged();
      showNote(
        context,
        r.warnings.isEmpty ? 'برگردانده شد.' : r.warnings.first,
      );
    } on LedgerException catch (x) {
      showNote(context, x.message);
    }
  }
}
