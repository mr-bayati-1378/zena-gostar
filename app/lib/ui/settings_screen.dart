/// تنظیمات: اسم، روند کار، واحد پول، و وصل کردن دستگاه دیگر.
library;

import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../core/business.dart';
import '../core/money.dart';
import 'onboarding.dart' show capabilityGroups;
import 'theme.dart';
import 'visuals.dart';
import 'widgets.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final p = app.profile!;

    void toggle(Capability c, bool on) {
      final next = normalizeCaps(
        on ? {...p.capabilities, c} : ({...p.capabilities}..remove(c)),
      );
      if (!hasCoreWork(next)) {
        showNote(context, 'دست‌کم یکی از «کار اصلی» باید روشن بماند.');
        return;
      }
      app.update(capabilities: next);
    }

    return Scaffold(
      appBar: PageBar(title: const Text('تنظیمات')),
      body: PageColumn(
        children: [
          Group(
            header: 'کسب‌وکار',
            children: [
              ListRow(
                title: p.name,
                subtitle: p.kind.label,
                leading: IconBadge(p.kind.icon, p.kind.color),
                onTap: () => _push(context, const _EditName()),
              ),
            ],
          ),
          ...capabilityGroups(p.capabilities, toggle),
          Group(
            header: 'نمایش مبلغ',
            children: [
              for (final u in MoneyUnit.values)
                ChoiceRow(
                  title: u.label,
                  subtitle: 'مثلاً ${Money.fromToman(125000).format(unit: u)}',
                  selected: p.unit == u,
                  onTap: () => app.update(unit: u),
                ),
            ],
          ),
          Group(
            header: 'دستگاه‌ها',
            children: [
              ListRow(
                title: 'وصل کردن دستگاه دیگر',
                subtitle:
                    'گوشی یا کامپیوتر دیگرت را با همین تنظیمات راه بینداز',
                leading: const IconBadge(LucideIcons.monitorSmartphone, C.gray),
                onTap: () => _push(context, const _ShareCode()),
              ),
              ListRow(
                title: 'گرفتن تنظیمات تازه از کد',
                subtitle: 'اگر روی دستگاه دیگر چیزی را عوض کرده‌ای',
                leading: const IconBadge(LucideIcons.refreshCw, C.gray),
                onTap: () => _push(context, const _ImportCode()),
              ),
            ],
          ),
        ],
      ),
    );
  }

  static void _push(BuildContext context, Widget page) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
}

class _EditName extends StatefulWidget {
  const _EditName();
  @override
  State<_EditName> createState() => _EditNameState();
}

class _EditNameState extends State<_EditName> {
  late final _c = TextEditingController(
    text: AppScope.of(context).profile!.name,
  );

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    await AppScope.of(context).update(name: _c.text.trim());
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final valid = _c.text.trim().isNotEmpty;
    return Scaffold(
      appBar: PageBar(title: const Text('اسم کسب‌وکار')),
      body: PageColumn(
        children: [
          const SizedBox(height: 12),
          TextField(
            controller: _c,
            autofocus: true,
            maxLength: 60,
            style: T.body,
            decoration: const InputDecoration(counterText: ''),
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => valid ? _save() : null,
          ),
        ],
      ),
      bottomNavigationBar: BottomAction(
        child: PrimaryButton(label: 'ذخیره', onPressed: valid ? _save : null),
      ),
    );
  }
}

class _ShareCode extends StatelessWidget {
  const _ShareCode();

  @override
  Widget build(BuildContext context) {
    final code = ConnectionCode.encode(AppScope.of(context).profile!);
    return Scaffold(
      appBar: PageBar(title: const Text('وصل کردن دستگاه دیگر')),
      body: PageColumn(
        children: [
          const SizedBox(height: 8),
          const Group(
            children: [
              ListRow(title: '۱. برنامه را روی دستگاه دیگر نصب و باز کن'),
              ListRow(title: '۲. «به کسب‌وکاری که داری وصل شو» را بزن'),
              ListRow(title: '۳. این کد را آن‌جا جای‌گذاری کن'),
            ],
          ),
          Group(
            header: 'کد اتصال',
            footer:
                'تا وقتی همگام‌سازی آنلاین ساخته نشده، اگر این‌جا تنظیمات را عوض کنی، '
                'روی دستگاه دیگر «گرفتن تنظیمات تازه از کد» را بزن.',
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  code,
                  textDirection: TextDirection.ltr,
                  style: T.code,
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ],
      ),
      bottomNavigationBar: BottomAction(
        child: PrimaryButton(
          label: 'کپی کد',
          icon: LucideIcons.copy,
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: code));
            if (context.mounted) showNote(context, 'کد کپی شد.');
          },
        ),
      ),
    );
  }
}

class _ImportCode extends StatefulWidget {
  const _ImportCode();
  @override
  State<_ImportCode> createState() => _ImportCodeState();
}

class _ImportCodeState extends State<_ImportCode> {
  final _c = TextEditingController();
  String? _error;
  BusinessProfile? _incoming;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _read(String text) {
    final current = AppScope.of(context).profile!;
    setState(() {
      _incoming = null;
      _error = null;
      if (text.trim().isEmpty) return;
      try {
        final p = ConnectionCode.decode(text);
        if (p.id != current.id) {
          _error = 'این کد مال کسب‌وکار دیگری است («${p.name}»).';
        } else if (p.revision <= current.revision) {
          _error = 'تنظیمات این دستگاه همین حالا به‌روزتر یا یکسان است.';
        } else {
          _incoming = p;
        }
      } on FormatException catch (e) {
        _error = e.message;
      }
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: PageBar(title: const Text('گرفتن تنظیمات تازه')),
    body: PageColumn(
      children: [
        const SizedBox(height: 12),
        TextField(
          controller: _c,
          textDirection: TextDirection.ltr,
          minLines: 2,
          maxLines: 3,
          style: T.code,
          decoration: InputDecoration(
            hintText: 'ZG1-…',
            hintTextDirection: TextDirection.ltr,
            errorText: _error,
            errorMaxLines: 2,
            errorStyle: T.footnote.copyWith(color: C.danger),
          ),
          onChanged: _read,
        ),
      ],
    ),
    bottomNavigationBar: BottomAction(
      child: PrimaryButton(
        label: 'به‌روز کن',
        onPressed: _incoming == null
            ? null
            : () async {
                await AppScope.of(context).joinBusiness(_incoming!);
                if (context.mounted) Navigator.of(context).pop();
              },
      ),
    ),
  );
}
