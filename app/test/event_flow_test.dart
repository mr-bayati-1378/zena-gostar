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

Money t(int toman) => Money.fromToman(toman);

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
  testWidgets('خرید نسیه ← فروش نقد ← خرج ← برگرداندن، همه از رابط کاربری', (
    w,
  ) async {
    w.view.physicalSize = const Size(390, 1600) * 2;
    w.view.devicePixelRatio = 2;
    addTearDown(w.view.reset);
    final app = await AppController.load(MemoryProfileStore());
    await app.createBusiness(
      name: 'فروشگاه رضایی',
      kind: BusinessKind.retail,
      capabilities: kindPresets[BusinessKind.retail]!,
      unit: MoneyUnit.toman,
    );
    final l = app.ledger;
    final rice = l.addItem(
      name: 'برنج',
      unit: 'کیسه',
      salePrice: t(600000),
      purchasePrice: t(450000),
    );
    await w.pumpWidget(ZenaApp(controller: app));

    // ── خریدم، نسیه، از فروشنده‌ای که همین‌جا ساخته می‌شود
    await tapText(w, 'خریدم');
    await tapText(w, 'افزودن کالا');
    await tapText(w, 'برنج');
    await fill(w, 'چند کیسه؟', '10');
    await tapText(w, 'افزودن');
    expect(find.text('۱۰ کیسه × ۴۵۰٬۰۰۰ تومان'), findsOneWidget);
    await tapText(w, 'نسیه');
    await tapText(w, 'ادامه');
    expect(
      find.textContaining('فروشنده را مشخص کن'),
      findsOneWidget,
      reason: 'نسیه بدون طرف حساب',
    );
    await tapText(w, 'انتخاب کن');
    await w.enterText(find.byType(TextField).first, 'پخش البرز');
    await w.pump();
    await tapText(w, 'ساختن «پخش البرز»');
    await tapText(w, 'ذخیره');
    await tapText(w, 'ادامه');

    expect(find.text('درست است؟'), findsOneWidget);
    expect(
      find.textContaining('۱۰ کیسه «برنج» به انبار اضافه می‌شود'),
      findsOneWidget,
    );
    expect(
      find.textContaining('تو ۴٬۵۰۰٬۰۰۰ تومان به پخش البرز بدهکار می‌شوی'),
      findsOneWidget,
    );
    expect(
      l.stock(rice).qty,
      Qty.zero,
      reason: 'قبل از تأیید هیچ چیز ثبت نشده',
    );
    await tapText(w, 'تأیید و ثبت');

    final supplier = l.parties().single.id;
    expect(l.stock(rice).qty, Qty.of(10));
    expect(l.partyBalance(supplier), t(-4500000));
    expect(find.text('امروز'), findsOneWidget, reason: 'برگشت به صفحه اصلی');

    // ── فروختم، نقد، با تخفیف
    await tapText(w, 'فروختم');
    await tapText(w, 'افزودن کالا');
    await tapText(w, 'برنج');
    await fill(w, 'چند کیسه؟', '۳');
    await tapText(w, 'افزودن');
    await fill(w, 'تخفیف کل', '۵۰٬۰۰۰');
    expect(find.textContaining('جمع ۱٬۷۵۰٬۰۰۰ تومان'), findsOneWidget);
    await tapText(w, 'ادامه');
    expect(
      find.textContaining('۱٬۷۵۰٬۰۰۰ تومان به صندوق می‌آید'),
      findsOneWidget,
    );
    await tapText(w, 'تأیید و ثبت');
    expect(l.stock(rice).qty, Qty.of(7));
    expect(l.balance(SysAccount.cash), t(1750000));
    expect(l.profit(), t(1750000 - 1350000));

    // ── خرج کردم
    await tapText(w, 'خرج کردم');
    await fill(w, 'مبلغ', '200000');
    await tapText(w, 'اجاره');
    await tapText(w, 'ادامه');
    await tapText(w, 'تأیید و ثبت');
    expect(l.balance(SysAccount.rent), t(200000));

    // ── سه رویداد در «امروز تا الان»؛ برگرداندن خرج
    final rows = l.events();
    expect(rows, hasLength(3));
    await w.scrollUntilVisible(
      find.text('۲۰۰٬۰۰۰'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await w.tap(find.text('۲۰۰٬۰۰۰'));
    await w.pumpAndSettle();
    await tapText(w, 'برگرداندن این رویداد');
    await w.tap(find.text('برگردان'));
    await w.pumpAndSettle();
    expect(l.balance(SysAccount.rent), Money.zero);
    expect(l.balance(SysAccount.cash), t(1750000));
    expect(find.textContaining('برگردانده شده'), findsOneWidget);
    expect(l.verify(), isEmpty);
  });
}
