import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zena_gostar/app.dart';
import 'package:zena_gostar/app_state.dart';
import 'package:zena_gostar/core/business.dart';
import 'package:zena_gostar/core/money.dart';
import 'package:zena_gostar/data/profile_store.dart';

Future<AppController> _fresh() => AppController.load(MemoryProfileStore());

Future<void> _tapText(WidgetTester t, String text) async {
  await t.ensureVisible(find.text(text));
  await t.tap(find.text(text));
  await t.pumpAndSettle();
}

void main() {
  testWidgets(
    'راه‌اندازی خدماتی ← صفحه اصلی فقط کارهای خدماتی را نشان می‌دهد',
    (t) async {
      final app = await _fresh();
      await t.pumpWidget(ZenaApp(controller: app, now: DateTime(2026, 12, 10)));

      expect(
        Directionality.of(t.element(find.text('کسب‌وکار تازه راه بینداز'))),
        TextDirection.rtl,
      );
      await _tapText(t, 'کسب‌وکار تازه راه بینداز');

      await t.enterText(find.byType(TextField), 'آرایشگاه نگین');
      await t.pump();
      await _tapText(t, 'ادامه');

      await _tapText(t, 'خدماتی');
      await _tapText(t, 'ادامه');

      // پیش‌فرض خدماتی: «خدمت» روشن است
      expect(find.text(Capability.services.question), findsOneWidget);
      await _tapText(t, 'ادامه');

      await _tapText(t, 'شروع کن');

      expect(app.profile!.name, 'آرایشگاه نگین');
      expect(app.profile!.kind, BusinessKind.services);
      expect(find.text('امروز'), findsOneWidget);
      expect(find.text('پنجشنبه ۱۹ آذر'), findsOneWidget);
      expect(find.text('کار انجام دادم'), findsOneWidget);
      expect(find.text('فروختم'), findsNothing);
      expect(find.text('خریدم'), findsNothing);
    },
  );

  testWidgets('بدون هیچ «کار اصلی»، دکمه ادامه غیرفعال است', (t) async {
    final app = await _fresh();
    await t.pumpWidget(ZenaApp(controller: app));
    await _tapText(t, 'کسب‌وکار تازه راه بینداز');
    await t.enterText(find.byType(TextField), 'کار من');
    await t.pump();
    await _tapText(t, 'ادامه');
    await _tapText(t, 'کار دیگری'); // هیچ پیش‌فرضی ندارد
    await _tapText(t, 'ادامه');

    final button = t.widget<FilledButton>(find.byType(FilledButton));
    expect(button.onPressed, isNull);
    expect(find.text('دست‌کم یکی از این‌ها را روشن کن.'), findsOneWidget);
  });

  testWidgets('دستگاه دوم با کد اتصال دقیقاً همان تنظیمات را می‌گیرد', (
    t,
  ) async {
    // دستگاه اول
    final deviceA = await _fresh();
    await deviceA.createBusiness(
      name: 'پخش البرز',
      kind: BusinessKind.wholesale,
      capabilities: {
        ...kindPresets[BusinessKind.wholesale]!,
        Capability.expiry,
      },
      unit: MoneyUnit.rial,
    );
    final code = ConnectionCode.encode(deviceA.profile!);

    // دستگاه دوم، تازه نصب‌شده
    final deviceB = await _fresh();
    await t.pumpWidget(ZenaApp(controller: deviceB));
    await _tapText(t, 'به کسب‌وکاری که داری وصل شو');
    await t.enterText(find.byType(TextField), code);
    await t.pump();
    await t.scrollUntilVisible(
      find.text('پخش البرز'),
      100,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('پخش البرز'), findsOneWidget);
    await _tapText(t, 'وصل شو');

    expect(deviceB.profile, deviceA.profile);
    expect(find.text('امروز'), findsOneWidget);
    expect(find.text('فروختم'), findsOneWidget);
  });
}
