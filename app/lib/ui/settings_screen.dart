/// تنظیمات: اسم، روند کار، واحد پول، و وصل کردن دستگاه دیگر.
library;

import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../core/business.dart';
import '../core/digits.dart';
import '../ledger/ledger.dart';
import '../core/money.dart';
import 'onboarding.dart' show capabilityGroups;
import 'sync_screen.dart';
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
            header: 'پول و مالیات',
            children: [
              ListRow(
                title: 'صندوق و حساب‌های بانکی',
                subtitle: app.ledger
                    .moneyAccounts()
                    .map((a) => a.name)
                    .join('، '),
                leading: const IconBadge(LucideIcons.landmark, C.gray),
                onTap: () => _push(context, const _MoneyAccounts()),
              ),
              SwitchRow(
                title: 'مالیات ارزش افزوده',
                subtitle: app.ledger.vatEnabled
                    ? '${toFaDigits(_percent(app.ledger.vatRateBp))} درصد روی فاکتورها حساب می‌شود'
                    : 'روی فاکتورها حساب نمی‌شود',
                value: app.ledger.vatEnabled,
                onChanged: (on) {
                  app.ledger.setVat(enabled: on);
                  app.ledgerChanged();
                },
              ),
              if (app.ledger.vatEnabled)
                ListRow(
                  title: 'درصد مالیات',
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '${toFaDigits(_percent(app.ledger.vatRateBp))}٪',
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
                  onTap: () => _push(context, const _VatRate()),
                ),
            ],
          ),
          Group(
            header: 'حسابدار',
            footer:
                'اگر حسابدار داری، این را روشن کن تا در «گزارش‌ها» تراز آزمایشی، '
                'ترازنامه و خروجی فایل را ببیند. کار روزمره تو عوض نمی‌شود.',
            children: [
              SwitchRow(
                title: 'حالت حسابدار',
                value: app.ledger.accountantMode,
                onChanged: (on) {
                  app.ledger.accountantMode = on;
                  app.ledgerChanged();
                },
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
                title: 'همگام‌سازی',
                subtitle: !app.sync.isOn
                    ? 'خاموش؛ داده‌ها فقط روی همین دستگاه است'
                    : app.sync.lastError != null
                    ? 'وصل نشد؛ دوباره امتحان می‌شود'
                    : 'روشن',
                leading: IconBadge(
                  LucideIcons.cloud,
                  app.sync.isOn && app.sync.lastError == null
                      ? C.green
                      : C.gray,
                ),
                onTap: () => _push(context, const SyncScreen()),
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
    final app = AppScope.of(context);
    final link = app.syncLink;
    final code = ConnectionCode.encode(app.profile!, sync: link);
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
            footer: link == null
                ? 'همگام‌سازی خاموش است: این کد فقط تنظیمات را می‌برد، نه خرید و فروش‌ها را. '
                      'برای یکی شدن داده‌ها اول «همگام‌سازی» را روشن کن.'
                : 'این کد کلید دفتر توست: هر کس آن را داشته باشد حساب‌هایت را می‌بیند. '
                      'فقط به دستگاه خودت یا همکار مطمئن بده.',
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

/// ۱۰۰۰ → «10»، ۹۵۰ → «9.5».
String _percent(int bp) {
  final whole = bp ~/ 100, frac = bp % 100;
  if (frac == 0) return '$whole';
  return '$whole.${frac.toString().padLeft(2, '0').replaceFirst(RegExp(r'0+$'), '')}';
}

class _VatRate extends StatefulWidget {
  const _VatRate();
  @override
  State<_VatRate> createState() => _VatRateState();
}

class _VatRateState extends State<_VatRate> {
  final _c = TextEditingController();
  String? _error;
  bool _loaded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loaded) return;
    _loaded = true;
    _c.text = toFaDigits(_percent(AppScope.of(context).ledger.vatRateBp));
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _save() {
    final app = AppScope.of(context);
    final v = double.tryParse(toEnDigits(_c.text.trim()).replaceAll('٫', '.'));
    if (v == null || v < 0 || v > 100) {
      setState(() => _error = 'درصد را بین ۰ تا ۱۰۰ بنویس.');
      return;
    }
    app.ledger.setVat(rateBp: (v * 100).round());
    app.ledgerChanged();
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: PageBar(title: const Text('درصد مالیات')),
    body: PageColumn(
      children: [
        const SizedBox(height: 12),
        Group(
          footer: 'فقط روی فاکتورهای بعد از این اثر دارد؛ فاکتورهای ثبت‌شده عوض نمی‌شوند.',
          children: [
            FieldRow(
              label: 'درصد',
              controller: _c,
              suffix: '٪',
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              maxLength: 5,
              onChanged: (_) => setState(() => _error = null),
            ),
          ],
        ),
        if (_error != null) ErrorNote(_error!),
      ],
    ),
    bottomNavigationBar: BottomAction(
      child: PrimaryButton(label: 'ذخیره', onPressed: _save),
    ),
  );
}

class _MoneyAccounts extends StatefulWidget {
  const _MoneyAccounts();
  @override
  State<_MoneyAccounts> createState() => _MoneyAccountsState();
}

class _MoneyAccountsState extends State<_MoneyAccounts> {
  final _name = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _add() {
    final app = AppScope.of(context);
    try {
      app.ledger.addMoneyAccount(_name.text, bank: true);
      app.ledgerChanged();
      setState(() {
        _name.clear();
        _error = null;
      });
    } on LedgerException catch (e) {
      setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final l = app.ledger;
    final unit = app.profile!.unit;
    return Scaffold(
      appBar: PageBar(title: const Text('صندوق و حساب‌ها')),
      body: PageColumn(
        children: [
          const SizedBox(height: 12),
          Group(
            children: [
              for (final a in l.moneyAccounts())
                ListRow(
                  title: a.name,
                  subtitle: a.isBank ? 'حساب بانکی' : 'پول نقد',
                  leading: IconBadge(
                    a.isBank ? LucideIcons.landmark : LucideIcons.wallet,
                    C.gray,
                  ),
                  trailing: Text(
                    l.balanceOf(a.id).format(unit: unit),
                    style: T.amount.copyWith(color: C.secondary),
                  ),
                ),
            ],
          ),
          Group(
            header: 'حساب بانکی تازه',
            footer: 'اگر چند حساب یا کارت‌خوان داری، هر کدام را جدا اضافه کن.',
            children: [
              FieldRow(
                label: 'اسم حساب',
                controller: _name,
                hint: 'مثلاً ملت، کارت‌خوان',
                maxLength: 30,
                onChanged: (_) => setState(() => _error = null),
              ),
            ],
          ),
          if (_error != null) ErrorNote(_error!),
        ],
      ),
      bottomNavigationBar: BottomAction(
        child: PrimaryButton(
          label: 'افزودن حساب',
          onPressed: _name.text.trim().isEmpty ? null : _add,
        ),
      ),
    );
  }
}
