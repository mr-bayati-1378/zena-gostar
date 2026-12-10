/// اجزای مشترک رابط: گروه، سطر، نشان آیکون، دکمه اصلی، عنوان بزرگ.
library;

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// ستون محتوا با عرض محدود — روی دسکتاپ پهن نمی‌شود.
class PageColumn extends StatelessWidget {
  const PageColumn({super.key, required this.children, this.padding});
  final List<Widget> children;
  final EdgeInsets? padding;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: S.maxWidth),
      child: ListView(
        padding: padding ?? const EdgeInsets.fromLTRB(S.page, 8, S.page, 32),
        children: children,
      ),
    ),
  );
}

/// نوار بالای صفحه، هم‌عرض ستون محتوا — روی دسکتاپ از محتوا جدا نمی‌افتد.
class PageBar extends StatelessWidget implements PreferredSizeWidget {
  const PageBar({
    super.key,
    this.title,
    this.leading,
    this.actions,
    this.centerTitle = true,
    this.automaticallyImplyLeading = true,
  });
  final Widget? title;
  final Widget? leading;
  final List<Widget>? actions;
  final bool centerTitle;
  final bool automaticallyImplyLeading;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: C.ground,
    child: SafeArea(
      bottom: false,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: S.maxWidth + 16),
          child: AppBar(
            primary: false,
            title: title,
            leading: leading,
            actions: actions,
            centerTitle: centerTitle,
            automaticallyImplyLeading: automaticallyImplyLeading,
          ),
        ),
      ),
    ),
  );
}

class LargeTitle extends StatelessWidget {
  const LargeTitle(this.text, {super.key, this.subtitle});
  final String text;
  final String? subtitle;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 12, bottom: 20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(text, style: T.largeTitle),
        if (subtitle != null) ...[
          const SizedBox(height: 4),
          Text(subtitle!, style: T.body.copyWith(color: C.secondary)),
        ],
      ],
    ),
  );
}

/// گروهی از سطرها روی زمینه سفید، با سرتیتر و توضیح پایین اختیاری.
class Group extends StatelessWidget {
  const Group({super.key, required this.children, this.header, this.footer});
  final List<Widget> children;
  final String? header;
  final String? footer;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      rows.add(children[i]);
      if (i < children.length - 1) rows.add(const _Separator());
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (header != null)
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 16, bottom: 8),
              child: Text(header!, style: T.footnote),
            ),
          ClipRRect(
            borderRadius: BorderRadius.circular(S.radius),
            child: ColoredBox(
              color: C.surface,
              child: Column(children: rows),
            ),
          ),
          if (footer != null)
            Padding(
              padding: const EdgeInsetsDirectional.only(
                start: 16,
                end: 16,
                top: 8,
              ),
              child: Text(footer!, style: T.footnote),
            ),
        ],
      ),
    );
  }
}

class _Separator extends StatelessWidget {
  const _Separator();
  @override
  Widget build(BuildContext context) => const Padding(
    // از زیر آیکون شروع نمی‌شود، مثل اپل
    padding: EdgeInsetsDirectional.only(start: 60),
    child: Divider(height: 0.5, thickness: 0.5, color: C.separator),
  );
}

/// آیکون سفید روی مربع رنگی گرد — مثل تنظیمات آیفون.
class IconBadge extends StatelessWidget {
  const IconBadge(this.icon, this.color, {super.key, this.size = 32});
  final IconData icon;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(size * 0.26),
    ),
    child: Icon(icon, color: Colors.white, size: size * 0.6),
  );
}

/// یک سطر لیست. اگر [onTap] باشد فلش نشان می‌دهد؛ [trailing] جای فلش را می‌گیرد.
class ListRow extends StatelessWidget {
  const ListRow({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.trailing,
    this.onTap,
    this.showChevron = true,
    this.titleStyle,
  });

  final String title;
  final String? subtitle;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool showChevron;
  final TextStyle? titleStyle;

  @override
  Widget build(BuildContext context) {
    final content = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: S.rowMin),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            if (leading != null) ...[leading!, const SizedBox(width: 14)],
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: titleStyle ?? T.body),
                  if (subtitle != null) Text(subtitle!, style: T.footnote),
                ],
              ),
            ),
            if (trailing != null) ...[const SizedBox(width: 10), trailing!],
            if (trailing == null && onTap != null && showChevron)
              // در راست‌به‌چپ، فلش «جلو» به سمت چپ است
              const Icon(LucideIcons.chevronLeft, size: 20, color: C.tertiary),
          ],
        ),
      ),
    );
    if (onTap == null) return content;
    return Material(
      color: Colors.transparent,
      child: InkWell(onTap: onTap, child: content),
    );
  }
}

/// سطر انتخابی با تیک — برای یک گزینه از چند گزینه.
class ChoiceRow extends StatelessWidget {
  const ChoiceRow({
    super.key,
    required this.title,
    required this.selected,
    required this.onTap,
    this.subtitle,
    this.leading,
  });
  final String title;
  final String? subtitle;
  final Widget? leading;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    selected: selected,
    inMutuallyExclusiveGroup: true,
    child: ListRow(
      title: title,
      subtitle: subtitle,
      leading: leading,
      onTap: onTap,
      trailing: selected
          ? const Icon(LucideIcons.check, color: C.tint, size: 22)
          : const SizedBox(width: 22),
    ),
  );
}

/// سطر با کلید روشن/خاموش.
class SwitchRow extends StatelessWidget {
  const SwitchRow({
    super.key,
    required this.title,
    required this.value,
    required this.onChanged,
    this.subtitle,
  });
  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: ListRow(
      title: title,
      subtitle: subtitle,
      onTap: () => onChanged(!value),
      trailing: Switch(value: value, onChanged: onChanged),
    ),
  );
}

/// دکمه اصلی تمام‌عرض.
class PrimaryButton extends StatelessWidget {
  const PrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
  });
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 54,
    width: double.infinity,
    child: FilledButton(
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        backgroundColor: C.tint,
        disabledBackgroundColor: const Color(0xFFD1D1D6),
        disabledForegroundColor: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(S.radius),
        ),
        textStyle: T.bodyStrong,
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (icon != null) ...[Icon(icon, size: 20), const SizedBox(width: 8)],
          Text(label),
        ],
      ),
    ),
  );
}

/// نوار پایین صفحه برای دکمه اصلی — همیشه زیر انگشت شست.
class BottomAction extends StatelessWidget {
  const BottomAction({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: Align(
      alignment: Alignment.bottomCenter,
      heightFactor: 1,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: S.maxWidth),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(S.page, 8, S.page, 16),
          child: child,
        ),
      ),
    ),
  );
}

void showNote(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}
