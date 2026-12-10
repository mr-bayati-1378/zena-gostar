/// راه‌اندازی اولیه: یک سؤال در هر صفحه.
/// مسیر ۱ — کسب‌وکار تازه: اسم ← نوع کار ← روند کار ← واحد پول.
/// مسیر ۲ — وصل شدن به کسب‌وکار موجود با کد اتصال (تنظیمات عین دستگاه اول).
library;

import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../core/business.dart';
import '../core/money.dart';
import 'theme.dart';
import 'visuals.dart';
import 'widgets.dart';

enum _Step { welcome, name, kind, process, unit, join }

class OnboardingFlow extends StatefulWidget {
  const OnboardingFlow({super.key});

  @override
  State<OnboardingFlow> createState() => _OnboardingFlowState();
}

class _OnboardingFlowState extends State<OnboardingFlow> {
  final _history = <_Step>[_Step.welcome];
  _Step get _step => _history.last;

  final _name = TextEditingController();
  BusinessKind? _kind;
  Set<Capability> _caps = {};
  MoneyUnit _unit = MoneyUnit.toman;
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _go(_Step s) => setState(() => _history.add(s));
  void _back() => setState(() => _history.removeLast());

  void _pickKind(BusinessKind k) => setState(() {
    if (_kind != k) _caps = {...kindPresets[k]!};
    _kind = k;
  });

  Future<void> _finish() async {
    setState(() => _saving = true);
    await AppScope.of(context).createBusiness(
      name: _name.text,
      kind: _kind!,
      capabilities: normalizeCaps(_caps),
      unit: _unit,
    );
  }

  /// شماره قدم برای مسیر کسب‌وکار تازه (۱ تا ۴).
  int? get _stepNumber => switch (_step) {
    _Step.name => 1,
    _Step.kind => 2,
    _Step.process => 3,
    _Step.unit => 4,
    _ => null,
  };

  @override
  Widget build(BuildContext context) {
    final (body, action) = switch (_step) {
      _Step.welcome => (_welcome(), null),
      _Step.name => (_nameStep(), _nameAction()),
      _Step.kind => (_kindStep(), _kindAction()),
      _Step.process => (_processStep(), _processAction()),
      _Step.unit => (_unitStep(), _unitAction()),
      _Step.join => (const _JoinStep(), null),
    };

    return PopScope(
      canPop: _history.length == 1,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Scaffold(
        appBar: PageBar(
          automaticallyImplyLeading: false,
          leading: _history.length > 1
              ? IconButton(
                  tooltip: 'قبلی',
                  // در راست‌به‌چپ «برگشت» به سمت راست است
                  icon: const Icon(LucideIcons.chevronRight, size: 26),
                  onPressed: _back,
                )
              : null,
          title: _stepNumber == null
              ? null
              : Text('قدم ${_fa(_stepNumber!)} از ۴', style: T.footnote),
        ),
        body: AnimatedSwitcher(
          duration: const Duration(milliseconds: 220),
          switchInCurve: Curves.easeOutCubic,
          child: KeyedSubtree(key: ValueKey(_step), child: body),
        ),
        bottomNavigationBar: action == null
            ? null
            : BottomAction(child: action),
      ),
    );
  }

  // ───────────── خوش‌آمد ─────────────

  Widget _welcome() => PageColumn(
    children: [
      const SizedBox(height: 48),
      const LargeTitle(
        'حساب و انبارت، بدون دردسر',
        subtitle:
            'بگو چه خریدی و چه فروختی؛ موجودی و حساب‌ها خودشان درست می‌شوند.',
      ),
      Group(
        children: [
          ListRow(
            title: 'کسب‌وکار تازه راه بینداز',
            subtitle: 'چهار سؤال کوتاه، حدود یک دقیقه',
            leading: const IconBadge(LucideIcons.store, C.tint),
            onTap: () => _go(_Step.name),
          ),
          ListRow(
            title: 'به کسب‌وکاری که داری وصل شو',
            subtitle: 'اگر روی دستگاه دیگری نصبش کرده‌ای',
            leading: const IconBadge(LucideIcons.monitorSmartphone, C.gray),
            onTap: () => _go(_Step.join),
          ),
        ],
      ),
    ],
  );

  // ───────────── ۱. اسم ─────────────

  Widget _nameStep() => PageColumn(
    children: [
      const LargeTitle(
        'اسم کسب‌وکارت چیست؟',
        subtitle: 'روی فاکتورها و بالای صفحه نوشته می‌شود.',
      ),
      TextField(
        controller: _name,
        autofocus: true,
        style: T.body,
        textInputAction: TextInputAction.next,
        maxLength: 60,
        decoration: const InputDecoration(
          hintText: 'مثلاً فروشگاه رضایی',
          counterText: '',
        ),
        onChanged: (_) => setState(() {}),
        onSubmitted: (_) => _name.text.trim().isEmpty ? null : _go(_Step.kind),
      ),
    ],
  );

  Widget _nameAction() => PrimaryButton(
    label: 'ادامه',
    onPressed: _name.text.trim().isEmpty ? null : () => _go(_Step.kind),
  );

  // ───────────── ۲. نوع کار ─────────────

  Widget _kindStep() => PageColumn(
    children: [
      const LargeTitle(
        'چه کاری داری؟',
        subtitle: 'بر اساس جوابت، قدم بعد را برایت از قبل پر می‌کنیم.',
      ),
      Group(
        footer: _kind == BusinessKind.other
            ? 'در نسخه‌های بعد، دستیار هوشمند از روند کارت می‌پرسد و برنامه را دقیق برایت '
                  'می‌چیند. فعلاً در قدم بعد خودت انتخاب کن.'
            : null,
        children: [
          for (final k in BusinessKind.values)
            ChoiceRow(
              title: k.label,
              subtitle: k.hint,
              leading: IconBadge(k.icon, k.color),
              selected: _kind == k,
              onTap: () => _pickKind(k),
            ),
        ],
      ),
    ],
  );

  Widget _kindAction() => PrimaryButton(
    label: 'ادامه',
    onPressed: _kind == null ? null : () => _go(_Step.process),
  );

  // ───────────── ۳. روند کار ─────────────

  void _toggle(Capability c, bool on) =>
      setState(() => _caps = on ? {..._caps, c} : ({..._caps}..remove(c)));

  Widget _processStep() => PageColumn(
    children: [
      const LargeTitle(
        'روند کارت چطور است؟',
        subtitle:
            'هر چه روشن کنی، فقط همان در برنامه دیده می‌شود. بعداً از تنظیمات هم '
            'می‌شود عوضش کرد.',
      ),
      ...capabilityGroups(_caps, _toggle),
    ],
  );

  Widget _processAction() => PrimaryButton(
    label: 'ادامه',
    onPressed: hasCoreWork(_caps) ? () => _go(_Step.unit) : null,
  );

  // ───────────── ۴. واحد پول ─────────────

  Widget _unitStep() => PageColumn(
    children: [
      const LargeTitle('مبلغ‌ها را چطور ببینی؟'),
      Group(
        children: [
          for (final u in MoneyUnit.values)
            ChoiceRow(
              title: u.label,
              subtitle: 'مثلاً ${Money.fromToman(125000).format(unit: u)}',
              selected: _unit == u,
              onTap: () => setState(() => _unit = u),
            ),
        ],
      ),
    ],
  );

  Widget _unitAction() =>
      PrimaryButton(label: 'شروع کن', onPressed: _saving ? null : _finish);
}

/// گروه‌های سؤال روند کار — در راه‌اندازی و در تنظیمات مشترک است.
List<Widget> capabilityGroups(
  Set<Capability> caps,
  void Function(Capability, bool) onToggle,
) => [
  Group(
    header: 'کار اصلی',
    footer: hasCoreWork(caps) ? null : 'دست‌کم یکی از این‌ها را روشن کن.',
    children: [
      for (final c in workCaps)
        SwitchRow(
          title: c.question,
          subtitle: c.hint,
          value: caps.contains(c),
          onChanged: (v) => onToggle(c, v),
        ),
    ],
  ),
  Group(
    header: 'پول و حساب',
    children: [
      for (final c in moneyCaps)
        SwitchRow(
          title: c.question,
          subtitle: c.hint,
          value: caps.contains(c),
          onChanged: (v) => onToggle(c, v),
        ),
    ],
  ),
  if (needsStock(caps))
    Group(
      header: 'انبار',
      children: [
        for (final c in stockCaps)
          SwitchRow(
            title: c.question,
            subtitle: c.hint,
            value: caps.contains(c),
            onChanged: (v) => onToggle(c, v),
          ),
      ],
    ),
];

// ───────────── وصل شدن با کد ─────────────

class _JoinStep extends StatefulWidget {
  const _JoinStep();
  @override
  State<_JoinStep> createState() => _JoinStepState();
}

class _JoinStepState extends State<_JoinStep> {
  final _code = TextEditingController();
  BusinessProfile? _profile;
  SyncLink? _link;
  String? _error;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  void _read(String text) {
    setState(() {
      if (text.trim().isEmpty) {
        _profile = null;
        _error = null;
        return;
      }
      try {
        _profile = ConnectionCode.decode(text);
        _link = ConnectionCode.decodeSync(text);
        _error = null;
      } on FormatException catch (e) {
        _profile = null;
        _error = e.message;
      }
    });
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (data?.text == null) return;
    _code.text = data!.text!;
    _read(_code.text);
  }

  @override
  Widget build(BuildContext context) {
    final p = _profile;
    return Scaffold(
      body: PageColumn(
        children: [
          const LargeTitle(
            'کد اتصال را وارد کن',
            subtitle: 'روی دستگاه اول، در «تنظیمات» گزینه «وصل کردن دستگاه دیگر» را بزن.',
          ),
          TextField(
            controller: _code,
            style: T.code,
            textDirection: TextDirection.ltr,
            minLines: 2,
            maxLines: 3,
            decoration: InputDecoration(
              hintText: 'ZG1-…',
              hintTextDirection: TextDirection.ltr,
              errorText: _error,
              errorStyle: T.footnote.copyWith(color: C.danger),
            ),
            onChanged: _read,
          ),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              onPressed: _paste,
              icon: const Icon(LucideIcons.clipboardPaste, size: 18),
              label: const Text('جای‌گذاری از حافظه'),
            ),
          ),
          const SizedBox(height: 16),
          if (p != null) ...[
            Group(
              header: 'این کسب‌وکار پیدا شد',
              footer: 'این دستگاه دقیقاً همین تنظیمات را می‌گیرد.',
              children: [
                ListRow(
                  title: p.name,
                  subtitle: p.kind.label,
                  leading: IconBadge(p.kind.icon, p.kind.color),
                ),
                ListRow(
                  title: 'بخش‌های روشن',
                  subtitle: p.capabilities.isEmpty
                      ? '—'
                      : Capability.values
                            .where(p.has)
                            .map((c) => c.question)
                            .join('، '),
                ),
              ],
            ),
          ],
        ],
      ),
      bottomNavigationBar: BottomAction(
        child: PrimaryButton(
          label: 'وصل شو',
          icon: LucideIcons.link,
          onPressed: p == null
              ? null
              : () => AppScope.of(context).joinBusiness(p, link: _link),
        ),
      ),
    );
  }
}

String _fa(int n) => '۰۱۲۳۴۵۶۷۸۹'[n];
