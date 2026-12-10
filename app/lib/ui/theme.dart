/// پایه طراحی Zena Gostar — به سبک اپ‌های تنظیمات و کیف پول اپل:
/// زمینه خاکستری روشن، گروه‌های سفید، خط‌های جداکننده نازک، بدون سایه.
/// عمق فقط با تضاد زمینه و گروه ساخته می‌شود.
library;

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

abstract final class C {
  // زمینه و سطح
  static const ground = Color(0xFFF2F2F7);
  static const surface = Color(0xFFFFFFFF);
  static const separator = Color(0xFFD8D8DC);
  static const pressed = Color(0xFFE5E5EA);

  // متن
  static const label = Color(0xFF111114);
  static const secondary = Color(0xFF6C6C72); // 5.0:1 روی سفید، 4.6:1 روی زمینه
  static const tertiary = Color(0xFF9A9AA0); // فقط برای آیکون فلش، نه متن

  // رنگ برند — فقط برای دکمه اصلی، انتخاب، و لینک‌ها
  static const tint = Color(0xFF0D6E57);

  // رنگ آیکون هر نوع کار — نسخه‌های پرتضاد رنگ‌های سیستمی اپل
  static const green = Color(0xFF248A3D);
  static const orange = Color(0xFFC93400);
  static const blue = Color(0xFF0040DD);
  static const indigo = Color(0xFF3634A3);
  static const pink = Color(0xFFD30F45);
  static const teal = Color(0xFF0071A4);
  static const brown = Color(0xFF7F6545);
  static const gray = Color(0xFF636366);

  static const danger = Color(0xFFD70015);
}

abstract final class S {
  static const page = 20.0; // فاصله از لبه صفحه
  static const rowMin = 56.0; // حداقل ارتفاع سطر — برای انگشت
  static const radius = 14.0;
  static const maxWidth = 640.0; // روی دسکتاپ، ستون خوانا
}

/// مقیاس تایپ — چهار اندازه اصلی، نه بیشتر.
abstract final class T {
  static const _f = 'Vazirmatn';
  static const largeTitle = TextStyle(
    fontFamily: _f,
    fontSize: 30,
    height: 1.35,
    fontWeight: FontWeight.w700,
    color: C.label,
  );
  static const title = TextStyle(
    fontFamily: _f,
    fontSize: 20,
    height: 1.45,
    fontWeight: FontWeight.w700,
    color: C.label,
  );
  static const body = TextStyle(
    fontFamily: _f,
    fontSize: 16.5,
    height: 1.55,
    color: C.label,
  );
  static const bodyStrong = TextStyle(
    fontFamily: _f,
    fontSize: 16.5,
    height: 1.55,
    fontWeight: FontWeight.w500,
    color: C.label,
  );
  static const footnote = TextStyle(
    fontFamily: _f,
    fontSize: 13.5,
    height: 1.6,
    color: C.secondary,
  );

  /// کد اتصال و متن‌های فنی: لاتین و تک‌عرض (فونت FD رقم‌ها را فارسی می‌کند).
  static const code = TextStyle(
    fontFamily: 'Consolas',
    fontFamilyFallback: ['Menlo', 'Roboto Mono', 'monospace'],
    fontSize: 13,
    height: 1.6,
    color: C.label,
  );

  /// برای مبالغ و عددها. رقم هم‌عرض نمی‌خواهیم: صفر فارسی باریک است و با
  /// عرض ثابت، عدد «۱٬۰۰۰٬۰۰۰» از هم باز و ناخوانا می‌شود.
  static const amount = TextStyle(
    fontFamily: _f,
    fontSize: 16.5,
    height: 1.55,
    fontWeight: FontWeight.w500,
    color: C.label,
  );
}

ThemeData buildTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: C.tint,
    surface: C.surface,
  ).copyWith(primary: C.tint, onPrimary: Colors.white);

  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    fontFamily: 'Vazirmatn',
    scaffoldBackgroundColor: C.ground,
    splashFactory: NoSplash.splashFactory, // بدون موج؛ فقط تغییر رنگ هنگام لمس
    highlightColor: C.pressed,
    hoverColor: const Color(0x0A000000),
    dividerColor: C.separator,
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: C.tint,
      selectionColor: C.tint.withValues(alpha: 0.22),
      selectionHandleColor: C.tint,
    ),
    pageTransitionsTheme: PageTransitionsTheme(
      builders: {
        for (final p in TargetPlatform.values)
          p: const FadeForwardsPageTransitionsBuilder(),
      },
    ),
    actionIconTheme: ActionIconThemeData(
      // برگشت در راست‌به‌چپ به سمت راست است؛ آیکون از Lucide تا همه جا یکسان باشد
      backButtonIconBuilder: (_) =>
          const Icon(LucideIcons.chevronRight, size: 26),
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: C.ground,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: true,
      titleTextStyle: T.bodyStrong,
      iconTheme: IconThemeData(color: C.tint),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: const WidgetStatePropertyAll(Colors.white),
      trackColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected)
            ? C.green
            : const Color(0xFFE3E3E8),
      ),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
    ),
    inputDecorationTheme: const InputDecorationTheme(
      filled: true,
      fillColor: C.surface,
      contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      hintStyle: TextStyle(fontFamily: 'Vazirmatn', color: C.tertiary),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(S.radius)),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(S.radius)),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(S.radius)),
        borderSide: BorderSide(color: C.tint, width: 1.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(S.radius)),
        borderSide: BorderSide(color: C.danger, width: 1.5),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(S.radius)),
        borderSide: BorderSide(color: C.danger, width: 1.5),
      ),
    ),
    snackBarTheme: const SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: Color(0xFF2C2C2E),
      contentTextStyle: TextStyle(
        fontFamily: 'Vazirmatn',
        fontSize: 15,
        color: Colors.white,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(12)),
      ),
    ),
  );
}
