// عکس صفحه‌ها با فونت و آیکون واقعی، در اندازه گوشی و دسکتاپ.
// اجرا:  flutter test test_screens --update-goldens
// خروجی: test_screens/out/*.png  (جزو تست‌های عادی نیست)
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zena_gostar/app.dart';
import 'package:zena_gostar/app_state.dart';
import 'package:zena_gostar/core/business.dart';
import 'package:zena_gostar/core/money.dart';
import 'package:zena_gostar/data/profile_store.dart';

Future<void> _loadFonts() async {
  final vaz = FontLoader('Vazirmatn');
  for (final w in ['Regular', 'Medium', 'Bold']) {
    vaz.addFont(rootBundle.load('assets/fonts/Vazirmatn-FD-$w.ttf'));
  }
  await vaz.load();
  await (FontLoader('packages/lucide_icons_flutter/Lucide')
        ..addFont(rootBundle.load('packages/lucide_icons_flutter/assets/lucide.ttf')))
      .load();
}

const _sizes = {
  'phone': (Size(390, 844), 2.0),
  'desktop': (Size(1280, 800), 1.0),
};

void main() {
  setUpAll(_loadFonts);

  for (final MapEntry(key: device, value: (size, dpr)) in _sizes.entries) {
    Future<void> setSize(WidgetTester t) async {
      t.view.physicalSize = size * dpr;
      t.view.devicePixelRatio = dpr;
      addTearDown(t.view.reset);
    }

    Future<void> shot(WidgetTester t, String name) async {
      await t.pumpAndSettle();
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/$device-$name.png'));
    }

    Future<void> tap(WidgetTester t, String text) async {
      await t.scrollUntilVisible(find.text(text), 200,
          scrollable: find.byType(Scrollable).last);
      await t.tap(find.text(text).first);
      await t.pumpAndSettle();
    }

    testWidgets('$device: راه‌اندازی فروشگاهی', (t) async {
      await setSize(t);
      final app = await AppController.load(MemoryProfileStore());
      await t.pumpWidget(ZenaApp(controller: app, now: DateTime(2026, 12, 10)));
      await shot(t, '1-welcome');

      await tap(t, 'کسب‌وکار تازه راه بینداز');
      await t.enterText(find.byType(TextField), 'فروشگاه رضایی');
      await shot(t, '2-name');
      await tap(t, 'ادامه');

      await tap(t, 'فروشگاهی');
      await shot(t, '3-kind');
      await tap(t, 'ادامه');
      await shot(t, '4-process');
      await tap(t, 'ادامه');
      await shot(t, '5-unit');
      await tap(t, 'شروع کن');
      await shot(t, '6-home-retail');

      await t.tap(find.byTooltip('تنظیمات'));
      await shot(t, '7-settings');
      await tap(t, 'وصل کردن دستگاه دیگر');
      await shot(t, '8-share-code');
    });

    testWidgets('$device: خدماتی و دستگاه دوم', (t) async {
      await setSize(t);
      final a = await AppController.load(MemoryProfileStore());
      await a.createBusiness(
        name: 'تعمیرگاه موبایل آرش',
        kind: BusinessKind.services,
        capabilities: kindPresets[BusinessKind.services]!,
        unit: MoneyUnit.toman,
      );
      final b = await AppController.load(MemoryProfileStore());
      await t.pumpWidget(ZenaApp(controller: b, now: DateTime(2026, 12, 10)));
      await tap(t, 'به کسب‌وکاری که داری وصل شو');
      await t.enterText(find.byType(TextField), ConnectionCode.encode(a.profile!));
      await shot(t, '9-join');
      await tap(t, 'وصل شو');
      await shot(t, '10-home-services');
    });
  }
}
