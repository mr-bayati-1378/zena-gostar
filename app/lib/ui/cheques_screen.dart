/// چک‌ها: چه چک‌هایی گرفته‌ای و داده‌ای، سررسیدشان کی است، و هر اتفاقی که
/// برایشان می‌افتد (به بانک دادم، پاس شد، برگشت خورد) با یک تأیید.
library;

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../core/digits.dart';
import '../core/jalali.dart';
import '../ledger/drafts.dart';
import '../ledger/ledger.dart';
import 'common.dart';
import 'theme.dart';
import 'widgets.dart';

const _open = {'inHand', 'deposited', 'issued'};

class ChequesScreen extends StatelessWidget {
  const ChequesScreen({super.key, this.now});
  final DateTime? now;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final l = app.ledger;
    final unit = app.profile!.unit;
    final all = l.cheques();
    final today = now ?? DateTime.now();
    final incoming = all.where((c) => c.incoming && _open.contains(c.status));
    final outgoing = all.where((c) => !c.incoming && _open.contains(c.status));
    final closed = all
        .where((c) => !_open.contains(c.status))
        .toList()
        .reversed
        .take(20);

    Widget row(ChequeInfo c) {
      final days = DateTime(
        c.dueDate.year,
        c.dueDate.month,
        c.dueDate.day,
      ).difference(DateTime(today.year, today.month, today.day)).inDays;
      final isOpen = _open.contains(c.status);
      final due = !isOpen
          ? chequeEveryday(c.status)
          : days < 0
          ? '${toFaDigits('${-days}')} روز از سررسید گذشته'
          : days == 0
          ? 'سررسید امروز است'
          : 'سررسید ${formatJalali(c.dueDate)}';
      return ListRow(
        title: l.party(c.partyId).name,
        subtitle: '$due، بانک ${c.bank}',
        subtitleStyle: isOpen && days <= 0
            ? T.footnote.copyWith(color: C.danger)
            : null,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(c.amount.format(unit: unit, withUnit: false), style: T.amount),
            const SizedBox(width: 6),
            const Icon(LucideIcons.chevronLeft, size: 20, color: C.tertiary),
          ],
        ),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => ChequeScreen(chequeId: c.id)),
        ),
      );
    }

    return Scaffold(
      appBar: const PageBar(),
      body: PageColumn(
        children: [
          const LargeTitle('چک‌ها'),
          if (all.isEmpty)
            const Group(
              footer:
                  'هر وقت هنگام فروش یا خرید «چک گرفتم» یا «چک دادم» را بزنی، '
                  'چک این‌جا می‌آید و سررسیدش را یادت می‌اندازیم.',
              children: [
                ListRow(
                  title: 'هنوز چکی ثبت نشده',
                  leading: IconBadge(LucideIcons.scrollText, C.gray),
                ),
              ],
            ),
          if (incoming.isNotEmpty)
            Group(
              header: 'چک‌هایی که گرفته‌ای',
              children: [for (final c in incoming) row(c)],
            ),
          if (outgoing.isNotEmpty)
            Group(
              header: 'چک‌هایی که داده‌ای',
              children: [for (final c in outgoing) row(c)],
            ),
          if (closed.isNotEmpty)
            Group(
              header: 'تمام‌شده‌ها',
              children: [for (final c in closed) row(c)],
            ),
        ],
      ),
    );
  }
}

class ChequeScreen extends StatelessWidget {
  const ChequeScreen({super.key, required this.chequeId});
  final String chequeId;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final l = app.ledger;
    final unit = app.profile!.unit;
    final c = l.cheques().firstWhere((x) => x.id == chequeId);
    final party = l.party(c.partyId).name;
    final amount = c.amount.format(unit: unit);
    Widget v(String s) => Text(s, style: T.body.copyWith(color: C.secondary));

    // (عنوان، توضیح اثر، عمل، خطرناک؟)
    final actions = <(String, String, ChequeAction, bool)>[
      if (c.incoming && c.status == 'inHand') ...[
        (
          'به بانک دادم',
          'چک به حساب بانکی‌ات خوابانده می‌شود و منتظر پاس شدن می‌ماند.',
          ChequeAction.deposit,
          false,
        ),
        (
          'نقد گرفتم',
          '$amount به صندوق می‌آید و چک بسته می‌شود.',
          ChequeAction.clear,
          false,
        ),
        (
          'برگشت خورد',
          '$party دوباره $amount به تو بدهکار می‌شود.',
          ChequeAction.bounce,
          true,
        ),
        (
          'به خودش پس دادم',
          'چک بسته می‌شود و $party دوباره $amount به تو بدهکار می‌شود.',
          ChequeAction.giveBack,
          true,
        ),
      ],
      if (c.incoming && c.status == 'deposited') ...[
        (
          'پاس شد',
          '$amount به حساب بانکی‌ات می‌آید.',
          ChequeAction.clear,
          false,
        ),
        (
          'برگشت خورد',
          '$party دوباره $amount به تو بدهکار می‌شود.',
          ChequeAction.bounce,
          true,
        ),
      ],
      if (c.incoming && c.status == 'endorsed')
        (
          'برگشت خورد',
          '$party دوباره $amount به تو بدهکار می‌شود و تو به کسی که چک را گرفته بود بدهکار می‌شوی.',
          ChequeAction.bounce,
          true,
        ),
      if (!c.incoming && c.status == 'issued') ...[
        (
          'پاس شد',
          '$amount از حساب بانکی‌ات کم می‌شود.',
          ChequeAction.clear,
          false,
        ),
        (
          'برگشت خورد',
          'تو دوباره $amount به $party بدهکار می‌شوی.',
          ChequeAction.bounce,
          true,
        ),
      ],
    ];

    Future<void> run((String, String, ChequeAction, bool) a) async {
      final ok = await showDialog<bool>(
        context: context,
        builder: (d) => AlertDialog(
          title: Text('${a.$1}؟', style: T.title),
          content: Text(a.$2, style: T.body),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(d).pop(false),
              child: Text('نه', style: T.body.copyWith(color: C.tint)),
            ),
            TextButton(
              onPressed: () => Navigator.of(d).pop(true),
              child: Text(
                'بله، ثبت کن',
                style: T.bodyStrong.copyWith(color: a.$4 ? C.danger : C.tint),
              ),
            ),
          ],
        ),
      );
      if (ok != true || !context.mounted) return;
      try {
        l.post(ChequeActionDraft(chequeId: chequeId, action: a.$3));
        app.ledgerChanged();
        showNote(context, 'ثبت شد.');
      } on LedgerException catch (e) {
        showNote(context, e.message);
      }
    }

    return Scaffold(
      appBar: const PageBar(),
      body: PageColumn(
        children: [
          LargeTitle(
            c.incoming ? 'چکِ $party' : 'چک تو به $party',
            subtitle: chequeEveryday(c.status),
          ),
          Group(
            children: [
              ListRow(
                title: 'مبلغ',
                trailing: Text(amount, style: T.title),
              ),
              ListRow(title: 'سررسید', trailing: v(formatJalali(c.dueDate))),
              ListRow(title: 'بانک', trailing: v(c.bank)),
              ListRow(
                title: 'شماره چک',
                trailing: Text(c.number, style: T.code),
              ),
              if (c.holderId != null)
                ListRow(
                  title: 'دست چه کسی است',
                  trailing: v(l.party(c.holderId!).name),
                ),
            ],
          ),
          if (actions.isNotEmpty)
            Group(
              header: 'چه شد؟',
              children: [
                for (final a in actions)
                  ListRow(
                    title: a.$1,
                    titleStyle: T.body.copyWith(
                      color: a.$4 ? C.danger : C.tint,
                    ),
                    showChevron: false,
                    onTap: () => run(a),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}
