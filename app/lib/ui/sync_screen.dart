/// همگام‌سازی: روشن کردن با نشانی سرور، وضعیت، و همگام کردن دستی.
library;

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../core/digits.dart';
import '../core/jalali.dart';
import '../sync/sync_engine.dart';
import 'theme.dart';
import 'widgets.dart';

class SyncScreen extends StatefulWidget {
  const SyncScreen({super.key});

  @override
  State<SyncScreen> createState() => _SyncScreenState();
}

class _SyncScreenState extends State<SyncScreen> {
  final _url = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _url.dispose();
    super.dispose();
  }

  Future<void> _enable() async {
    final app = AppScope.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await app.enableSync(_url.text);
      if (mounted) showNote(context, 'همگام‌سازی روشن شد.');
    } on SyncException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirmOff() async {
    final app = AppScope.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text('همگام‌سازی خاموش شود؟', style: T.title),
        content: Text(
          'داده‌های این دستگاه سر جایش می‌ماند، ولی دیگر با دستگاه‌های دیگر یکی نمی‌شود.',
          style: T.body,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(d).pop(false),
            child: Text(
              'نه، روشن بماند',
              style: T.body.copyWith(color: C.tint),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(d).pop(true),
            child: Text(
              'خاموش کن',
              style: T.bodyStrong.copyWith(color: C.danger),
            ),
          ),
        ],
      ),
    );
    if (ok == true) app.disableSync();
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final s = app.sync;
    final cfg = s.config;
    final last = s.lastSyncAt?.toLocal();
    final conflicts = cfg == null ? const <String>[] : s.conflicts();

    return Scaffold(
      appBar: PageBar(title: const Text('همگام‌سازی')),
      body: PageColumn(
        children: cfg == null
            ? [
                const SizedBox(height: 12),
                const Group(
                  footer:
                      'با همگام‌سازی، هر چه روی گوشی ثبت کنی روی کامپیوتر هم می‌آید و برعکس. '
                      'بدون اینترنت هم می‌توانی کار کنی؛ هر وقت وصل شدی خودش یکی می‌شود.',
                  children: [
                    ListRow(
                      title: 'همگام‌سازی خاموش است',
                      subtitle: 'داده‌ها فقط روی همین دستگاه است',
                      leading: IconBadge(LucideIcons.cloudOff, C.gray),
                    ),
                  ],
                ),
                Group(
                  header: 'سرور',
                  footer: _url.text.trim().toLowerCase().startsWith('http://')
                      ? 'این نشانی رمزگذاری ندارد (http). فقط برای سروری که داخل شبکه خودت است استفاده کن.'
                      : 'نشانی سروری که Zena Gostar روی آن نصب است.',
                  children: [
                    FieldRow(
                      label: 'نشانی',
                      controller: _url,
                      hint: 'https://sync.example.ir',
                      ltr: true,
                      keyboardType: TextInputType.url,
                      maxLength: 200,
                      onChanged: (_) => setState(() => _error = null),
                    ),
                  ],
                ),
                if (_error != null) ErrorNote(_error!),
              ]
            : [
                const SizedBox(height: 12),
                Group(
                  children: [
                    ListRow(
                      title: app.syncing
                          ? 'در حال همگام‌سازی…'
                          : s.lastError != null
                          ? 'به سرور وصل نشد'
                          : 'همه چیز همگام است',
                      subtitle:
                          s.lastError ??
                          (last == null
                              ? null
                              : 'آخرین بار ${formatJalali(last)}، ساعت '
                                    '${toFaDigits('${last.hour}:${last.minute.toString().padLeft(2, '0')}')}'),
                      leading: IconBadge(
                        s.lastError != null
                            ? LucideIcons.cloudOff
                            : LucideIcons.cloud,
                        s.lastError != null ? C.danger : C.green,
                      ),
                    ),
                    if (s.pending > 0)
                      ListRow(
                        title: 'منتظر فرستادن',
                        subtitle: 'با وصل شدن اینترنت خودش می‌رود',
                        trailing: Text(
                          toFaDigits('${s.pending}'),
                          style: T.amount,
                        ),
                      ),
                    ListRow(title: 'سرور', subtitle: cfg.serverUrl),
                  ],
                ),
                if (conflicts.isNotEmpty)
                  Group(
                    header: 'حواست باشد',
                    children: [
                      for (final c in conflicts.toSet())
                        ListRow(
                          title: c,
                          leading: const IconBadge(
                            LucideIcons.triangleAlert,
                            C.orange,
                          ),
                        ),
                      ListRow(
                        title: 'دیدم، پاک کن',
                        titleStyle: T.body.copyWith(color: C.tint),
                        showChevron: false,
                        onTap: () {
                          s.clearConflicts();
                          setState(() {});
                        },
                      ),
                    ],
                  ),
                Group(
                  footer: 'برای وصل کردن دستگاه دیگر، از «تنظیمات» کد اتصال را بگیر.',
                  children: [
                    ListRow(
                      title: 'خاموش کردن همگام‌سازی',
                      titleStyle: T.body.copyWith(color: C.danger),
                      showChevron: false,
                      onTap: _confirmOff,
                    ),
                  ],
                ),
              ],
      ),
      bottomNavigationBar: BottomAction(
        child: cfg == null
            ? PrimaryButton(
                label: _busy ? 'در حال وصل شدن…' : 'روشن کردن همگام‌سازی',
                onPressed: _busy || _url.text.trim().isEmpty ? null : _enable,
              )
            : PrimaryButton(
                label: app.syncing
                    ? 'در حال همگام‌سازی…'
                    : 'همین حالا همگام کن',
                icon: LucideIcons.refreshCw,
                onPressed: app.syncing ? null : () => app.syncNow(),
              ),
      ),
    );
  }
}
