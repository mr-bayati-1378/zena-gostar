import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zena_gostar/app.dart';
import 'package:zena_gostar/app_state.dart';
import 'package:zena_gostar/core/business.dart';
import 'package:zena_gostar/core/money.dart';
import 'package:zena_gostar/core/quantity.dart';
import 'package:zena_gostar/data/profile_store.dart';
import 'package:zena_gostar/ledger/chart.dart';
import 'package:zena_gostar/ledger/ledger.dart';

Future<AppController> retailApp() async {
  final app = await AppController.load(MemoryProfileStore());
  await app.createBusiness(
    name: 'فروشگاه رضایی',
    kind: BusinessKind.retail,
    capabilities: kindPresets[BusinessKind.retail]!,
    unit: MoneyUnit.toman,
  );
  return app;
}

Future<void> tapText(WidgetTester t, String text) async {
  await t.scrollUntilVisible(
    find.text(text),
    200,
    scrollable: find.byType(Scrollable).last,
  );
  await t.tap(find.text(text).first);
  await t.pumpAndSettle();
}

Future<void> fill(WidgetTester t, String label, String value) async {
  final field = find.descendant(
    of: find.ancestor(of: find.text(label), matching: find.byType(Row)).first,
    matching: find.byType(TextField),
  );
  await t.scrollUntilVisible(
    field,
    200,
    scrollable: find.byType(Scrollable).last,
  );
  await t.enterText(field, value);
  await t.pump();
}

void main() {
  testWidgets('تعریف کالا با موجودی اول، بعد شمارش و درست کردن موجودی', (
    t,
  ) async {
    t.view.physicalSize = const Size(390, 1400) * 2;
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    final app = await retailApp();
    await t.pumpWidget(ZenaApp(controller: app));

    await tapText(t, 'کالاها و انبار');
    expect(find.text('هنوز کالایی تعریف نکرده‌ای'), findsOneWidget);
    await tapText(t, 'کالای تازه');

    await fill(t, 'اسم', 'برنج طارم');
    await tapText(t, 'واحد');
    await tapText(t, 'کیلو');
    await fill(t, 'فروش هر کیلو', '۱۲۰٬۰۰۰');
    await fill(t, 'خرید هر کیلو', '100000');
    await fill(t, 'موجودی', '۲۵٫۵');
    await fill(t, 'کمتر از', '30');
    await tapText(t, 'ذخیره کالا');

    // صفحه کالا باز شد
    final l = app.ledger;
    final id = l.items().single.id;
    expect(l.stock(id).qty, Qty.milli(25500));
    expect(l.stock(id).value, Money.fromToman(2550000));
    expect(find.text('برنج طارم'), findsOneWidget);
    expect(find.text('۲۵٫۵ کیلو'), findsWidgets);

    await tapText(t, 'شمردم؛ موجودی را درست کن');
    await fill(t, 'شمردم', '24');
    expect(find.textContaining('۱٫۵ کیلو از انبار کم می‌شود'), findsOneWidget);
    await tapText(t, 'ثبت شمارش');
    expect(l.stock(id).qty, Qty.of(24));
    expect(l.balance(SysAccount.stockShortage), Money.fromToman(150000));
    expect(
      find.text('شمارش انبار'),
      findsOneWidget,
      reason: 'در تاریخچه ورود و خروج',
    );

    // برگشت به فهرست: «رو به اتمام» چون ۲۴ < ۳۰
    t.state<NavigatorState>(find.byType(Navigator)).pop();
    await t.pumpAndSettle();
    expect(find.text('رو به اتمام'), findsOneWidget);
    expect(l.verify(), isEmpty);
  });

  testWidgets('کسب‌وکار خدماتی ردیف انبار را نمی‌بیند', (t) async {
    final app = await AppController.load(MemoryProfileStore());
    await app.createBusiness(
      name: 'آرایشگاه',
      kind: BusinessKind.services,
      capabilities: kindPresets[BusinessKind.services]!,
      unit: MoneyUnit.toman,
    );
    await t.pumpWidget(ZenaApp(controller: app));
    expect(find.text('کالاها و انبار'), findsNothing);
  });
}
