/// صفحه «امروز» — فقط کارهایی که همین کسب‌وکار لازم دارد.
library;

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../core/actions.dart';
import '../core/digits.dart';
import '../core/jalali.dart';
import '../ledger/ledger.dart';
import 'inventory_screen.dart';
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
            children: [
              ListRow(
                title: 'ثبت با عکس فاکتور',
                subtitle: 'عکس بگیر؛ پیش‌نویس آماده می‌شود و تو تأیید می‌کنی.',
                titleStyle: T.bodyStrong,
                leading: const IconBadge(LucideIcons.camera, C.tint, size: 36),
                onTap: () => soon('عکس فاکتور'),
              ),
            ],
          ),
          if (needsStock(profile.capabilities)) _InventoryRow(),
          Group(
            header: 'چه شد؟',
            children: [
              for (final a in homeActions(profile))
                ListRow(
                  title: a.label,
                  subtitle: a.hint,
                  leading: IconBadge(a.icon, a.color),
                  onTap: () => soon(a.label),
                ),
            ],
          ),
          const Group(
            header: 'امروز تا الان',
            children: [
              ListRow(
                title: 'هنوز چیزی ثبت نشده',
                subtitle:
                    'اولین خرید یا فروشت را ثبت کن تا خلاصه روزت این‌جا بیاید.',
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// ورودی «کالاها و انبار» با خلاصه: چند کالا، چندتا رو به اتمام.
class _InventoryRow extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final l = AppScope.of(context).ledger;
    final count = l.items(kind: ItemKind.goods).length;
    final low = l.stockList(onlyLow: true).length;
    return Group(
      children: [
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
      ],
    );
  }
}
