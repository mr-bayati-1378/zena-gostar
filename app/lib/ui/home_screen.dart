/// صفحه «امروز» — فقط کارهایی که همین کسب‌وکار لازم دارد.
library;

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../core/actions.dart';
import '../core/business.dart';
import '../core/digits.dart';
import '../core/jalali.dart';
import '../ledger/ledger.dart';
import '../ledger/drafts.dart';
import 'event_flow.dart';
import 'events_screen.dart';
import 'assistant_screen.dart';
import 'cheques_screen.dart';
import 'inventory_screen.dart';
import 'reports_screen.dart';
import 'parties_screen.dart';
import 'settings_screen.dart';
import 'theme.dart';
import 'visuals.dart';
import 'widgets.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, this.now});

  /// برای تست؛ در برنامه واقعی تاریخ امروز.
  final DateTime? now;

  @override
  Widget build(BuildContext context) {
    final profile = AppScope.of(context).profile!;
    final today = now ?? DateTime.now();
    void soon(String what) =>
        showNote(context, '«$what» در مرحله‌های بعد ساخته می‌شود.');

    return Scaffold(
      appBar: PageBar(
        centerTitle: false,
        title: Text(
          profile.name,
          style: T.footnote.copyWith(fontWeight: FontWeight.w500),
        ),
        actions: [
          IconButton(
            tooltip: 'تنظیمات',
            icon: const Icon(LucideIcons.settings, size: 22),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const SettingsScreen()),
            ),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: PageColumn(
        children: [
          LargeTitle('امروز', subtitle: formatJalaliWithWeekday(today)),
          Group(
            header: 'چه شد؟',
            children: [
              for (final a in homeActions(profile))
                ListRow(
                  title: a.label,
                  subtitle: a.hint,
                  leading: IconBadge(a.icon, a.color),
                  onTap: () {
                    final kind = _ledgerKind(a);
                    if (kind == null) return soon(a.label);
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => EventFlow(kind: kind),
                      ),
                    );
                  },
                ),
            ],
          ),
          Group(
            header: 'راه سریع‌تر',
            children: [
              ListRow(
                title: 'ثبت با عکس فاکتور',
                subtitle: 'عکس بگیر؛ پیش‌نویس آماده می‌شود و تو تأیید می‌کنی.',
                leading: const IconBadge(LucideIcons.camera, C.tint),
                onTap: () => startInvoicePhoto(context),
              ),
              ListRow(
                title: 'به دستیار بگو',
                subtitle: 'بنویس چه شد؛ فرم را برایت پر می‌کند.',
                leading: const IconBadge(LucideIcons.sparkles, C.tint),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const AssistantScreen(),
                  ),
                ),
              ),
            ],
          ),
          const _SectionsGroup(),
          _TodayGroup(today: today),
        ],
      ),
    );
  }
}

/// ورودی «کالاها و انبار» با خلاصه: چند کالا، چندتا رو به اتمام.
/// بخش‌های برنامه: طرف حساب‌ها و (اگر کسب‌وکار کالا دارد) انبار.
class _SectionsGroup extends StatelessWidget {
  const _SectionsGroup();

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final l = app.ledger;
    final unit = app.profile!.unit;
    final count = l.items(kind: ItemKind.goods).length;
    final low = l.stockList(onlyLow: true).length;
    final (owed, owe) = l.partyTotals();
    final dueSoon = l.chequesDue().length;
    final partiesSub = owed.isZero && owe.isZero
        ? 'مشتری‌ها و فروشنده‌ها'
        : [
            if (!owed.isZero) 'طلب ${owed.format(unit: unit)}',
            if (!owe.isZero) 'بدهی ${owe.format(unit: unit)}',
          ].join('، ');
    return Group(
      children: [
        ListRow(
          title: 'طرف حساب‌ها',
          subtitle: partiesSub,
          leading: const IconBadge(LucideIcons.users, C.gray),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const PartiesScreen()),
          ),
        ),
        if (needsStock(app.profile!.capabilities))
          ListRow(
            title: 'کالاها و انبار',
            subtitle: count == 0
                ? 'کالاهایت را تعریف کن'
                : '${toFaDigits('$count')} کالا'
                      '${low == 0 ? '' : '، ${toFaDigits('$low')} تا رو به اتمام'}',
            leading: const IconBadge(LucideIcons.package, C.gray),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const InventoryScreen()),
            ),
          ),
        if (app.profile!.has(Capability.cheques))
          ListRow(
            title: 'چک‌ها',
            subtitle: dueSoon == 0
                ? 'چک‌هایی که گرفته‌ای و داده‌ای'
                : '${toFaDigits('$dueSoon')} چک تا یک هفته دیگر سررسید دارد',
            leading: const IconBadge(LucideIcons.scrollText, C.gray),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const ChequesScreen()),
            ),
          ),
        ListRow(
          title: 'گزارش‌ها',
          subtitle: 'سود، دارایی، بدهی',
          leading: const IconBadge(LucideIcons.chartNoAxesColumn, C.gray),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const ReportsScreen()),
          ),
        ),
      ],
    );
  }
}

LedgerKind? _ledgerKind(EventKind k) => switch (k) {
  EventKind.sale => LedgerKind.sale,
  EventKind.purchase => LedgerKind.purchase,
  EventKind.service => LedgerKind.service,
  EventKind.receive => LedgerKind.receive,
  EventKind.pay => LedgerKind.pay,
  EventKind.expense => LedgerKind.expense,
  EventKind.produce => null,
};

/// رویدادهای امروز، تازه‌ترین بالا.
class _TodayGroup extends StatelessWidget {
  const _TodayGroup({required this.today});
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final l = AppScope.of(context).ledger;
    final start = DateTime(today.year, today.month, today.day);
    final list = l.events(
      from: start,
      to: start.add(const Duration(days: 1)),
      limit: 50,
    );
    return Group(
      header: 'امروز تا الان',
      children: [
        if (list.isEmpty)
          const ListRow(
            title: 'هنوز چیزی ثبت نشده',
            subtitle:
                'اولین خرید یا فروشت را ثبت کن تا خلاصه روزت این‌جا بیاید.',
          )
        else
          for (final e in list) EventRow(e),
      ],
    );
  }
}
