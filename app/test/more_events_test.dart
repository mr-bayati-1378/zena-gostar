import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zena_gostar/app.dart';
import 'package:zena_gostar/app_state.dart';
import 'package:zena_gostar/core/business.dart';
import 'package:zena_gostar/core/money.dart';
import 'package:zena_gostar/core/quantity.dart';
import 'package:zena_gostar/data/profile_store.dart';
import 'package:zena_gostar/ledger/chart.dart';
import 'package:zena_gostar/ledger/drafts.dart';
import 'package:zena_gostar/ledger/ledger.dart';
import 'package:zena_gostar/ui/events_screen.dart';

Money t(int toman) => Money.fromToman(toman);

Future<void> tapText(WidgetTester w, String text) async {
  for (var i = 0; i < 50 && find.text(text).evaluate().isEmpty; i++) {
    await w.drag(find.byType(Scrollable).last, const Offset(0, -200));
    await w.pump();
  }
  await Scrollable.ensureVisible(
    w.element(find.text(text).first),
    alignment: 0.5,
  );
  await w.pump();
  await w.tap(find.text(text).first);
  await w.pumpAndSettle();
}

Future<AppController> start(WidgetTester w, BusinessKind kind) async {
  w.view.physicalSize = const Size(390, 2400) * 2;
  w.view.devicePixelRatio = 2;
  addTearDown(w.view.reset);
  final app = await AppController.load(MemoryProfileStore());
  await app.createBusiness(
    name: 'کارگاه رضایی',
    kind: kind,
    capabilities: kindPresets[kind]!,
    unit: MoneyUnit.toman,
  );
  return app;
}

void main() {
  testWidgets('مشتری بخشی از فاکتور را پس می‌آورد: انبار و حسابش درست می‌شود', (
    w,
  ) async {
    final app = await start(w, BusinessKind.retail);
    final l = app.ledger;
    final rice = l.addItem(name: 'برنج', unit: 'کیسه', salePrice: t(600000));
    final oil = l.addItem(name: 'روغن', unit: 'عدد', salePrice: t(100000));
    l.post(
      OpeningStockDraft(
        lines: [
          CostLine(itemId: rice, qty: Qty.of(10), unitCost: t(450000)),
          CostLine(itemId: oil, qty: Qty.of(10), unitCost: t(70000)),
        ],
      ),
    );
    final ali = l.addParty(name: 'علی احمدی');
    // ۴ کیسه برنج و ۲ روغن، با ۲۰۰ هزار تومان تخفیف کل، نسیه
    final sale = l.post(
      SaleDraft(
        lines: [
          InvoiceLine(itemId: rice, qty: Qty.of(4), unitPrice: t(600000)),
          InvoiceLine(itemId: oil, qty: Qty.of(2), unitPrice: t(100000)),
        ],
        payments: const [],
        partyId: ali,
        invoiceDiscount: Discount.amount(t(260000)),
      ),
    );
    expect(l.partyBalance(ali), t(2340000));
    final profitBefore = l.incomeStatement().netProfit;

    await w.pumpWidget(ZenaApp(controller: app));
    final nav = w.state<NavigatorState>(find.byType(Navigator));
    nav.push(
      MaterialPageRoute<void>(builder: (_) => EventScreen(eventId: sale.id)),
    );
    await w.pumpAndSettle();
    await tapText(w, 'مشتری جنس را پس آورد');
    expect(find.text('۴ از ۴ کیسه'), findsOneWidget);

    // فقط ۱ کیسه برنج برگشت؛ روغن برنگشت
    await tapText(w, 'برنج');
    await w.enterText(find.byType(TextField).last, '9');
    await tapText(w, 'تأیید');
    expect(find.text('بیشتر از ۴ کیسه نمی‌شود.'), findsOneWidget);
    await w.enterText(find.byType(TextField).last, '1');
    await tapText(w, 'تأیید');
    await tapText(w, 'روغن');
    await tapText(w, 'این برنگشت');
    expect(find.text('۱ از ۴ کیسه'), findsOneWidget);
    expect(find.text('برنگشت'), findsOneWidget);

    // سهم یک کیسه از تخفیف: ۲۶۰ × ۲۴۰۰/۲۶۰۰ ÷ ۴ = ۶۰ هزار ← ۵۴۰ هزار تومان
    expect(find.textContaining('جمع ۵۴۰٬۰۰۰ تومان'), findsOneWidget);
    await tapText(w, 'ادامه');
    expect(find.text('۱ کیسه «برنج» به انبار اضافه می‌شود.'), findsOneWidget);
    expect(
      find.text('۵۴۰٬۰۰۰ تومان از حساب علی احمدی کم می‌شود.'),
      findsOneWidget,
    );
    await tapText(w, 'تأیید و ثبت');

    expect(l.stock(rice).qty, Qty.of(7));
    expect(l.stock(oil).qty, Qty.of(8));
    expect(l.partyBalance(ali), t(1800000));
    // سود یک کیسه (۵۴۰ − ۴۵۰) از سود کم شده
    expect(profitBefore - l.incomeStatement().netProfit, t(90000));
    expect(l.returnedQty(sale.id), {rice: Qty.of(1)});
    expect(l.verify(), isEmpty);

    // بار دوم فقط ۳ کیسه برنج قابل برگشت است
    nav.push(
      MaterialPageRoute<void>(builder: (_) => EventScreen(eventId: sale.id)),
    );
    await w.pumpAndSettle();
    await tapText(w, 'مشتری جنس را پس آورد');
    expect(find.text('۳ از ۳ کیسه'), findsOneWidget);
    expect(find.text('۲ از ۲ عدد'), findsOneWidget);
  });

  testWidgets('جنس خریده را نقد پس می‌دهم', (w) async {
    final app = await start(w, BusinessKind.retail);
    final l = app.ledger;
    final rice = l.addItem(name: 'برنج', unit: 'کیسه');
    final buy = l.post(
      PurchaseDraft(
        lines: [
          InvoiceLine(itemId: rice, qty: Qty.of(5), unitPrice: t(400000)),
        ],
        payments: [Settlement.cash(t(2000000))],
      ),
    );
    l.post(OwnerDraft(amount: t(5000000), withdraw: false));
    final cashBefore = l.balance(SysAccount.cash);

    await w.pumpWidget(ZenaApp(controller: app));
    w
        .state<NavigatorState>(find.byType(Navigator))
        .push(
          MaterialPageRoute<void>(builder: (_) => EventScreen(eventId: buy.id)),
        );
    await w.pumpAndSettle();
    await tapText(w, 'جنس را پس دادم');
    await tapText(w, 'برنج');
    await w.enterText(find.byType(TextField).last, '2');
    await tapText(w, 'تأیید');
    expect(find.text('نقد پس گرفتم'), findsOneWidget);
    await tapText(w, 'ادامه');
    expect(find.text('۲ کیسه «برنج» از انبار کم می‌شود.'), findsOneWidget);
    expect(find.textContaining('۸۰۰٬۰۰۰ تومان به'), findsOneWidget);
    await tapText(w, 'تأیید و ثبت');

    expect(l.stock(rice).qty, Qty.of(3));
    expect(l.balance(SysAccount.cash) - cashBefore, t(800000));
    expect(l.verify(), isEmpty);
  });

  testWidgets('تولید کردم: مواد کم می‌شود و محصول با بهای مواد می‌آید', (
    w,
  ) async {
    final app = await start(w, BusinessKind.production);
    final l = app.ledger;
    final flour = l.addItem(name: 'آرد', unit: 'کیلو');
    final sugar = l.addItem(name: 'شکر', unit: 'کیلو');
    final cake = l.addItem(name: 'کیک', unit: 'عدد', salePrice: t(80000));
    l.post(
      OpeningStockDraft(
        lines: [
          CostLine(itemId: flour, qty: Qty.of(50), unitCost: t(30000)),
          CostLine(itemId: sugar, qty: Qty.of(20), unitCost: t(50000)),
        ],
      ),
    );
    await w.pumpWidget(ZenaApp(controller: app));
    await tapText(w, 'تولید کردم');

    await tapText(w, 'ادامه');
    expect(find.text('بگو چه ساختی.'), findsOneWidget);

    await tapText(w, 'انتخاب محصول');
    await tapText(w, 'کیک');
    await w.enterText(find.byType(TextField).first, '40');
    await tapText(w, 'افزودن ماده');
    await tapText(w, 'آرد');
    await w.enterText(find.byType(TextField).last, '10');
    await tapText(w, 'تأیید');
    await tapText(w, 'ماده دیگر');
    await tapText(w, 'شکر');
    await w.enterText(find.byType(TextField).last, '4');
    await tapText(w, 'تأیید');
    expect(find.text('۱۰ کیلو، در انبار ۵۰'), findsOneWidget);

    await tapText(w, 'ادامه');
    expect(find.text('بهای مواد مصرف‌شده'), findsOneWidget);
    expect(find.text('۵۰۰٬۰۰۰ تومان'), findsOneWidget);
    expect(find.text('۴۰ عدد «کیک» به انبار اضافه می‌شود.'), findsOneWidget);
    expect(find.text('۱۰ کیلو «آرد» از انبار کم می‌شود.'), findsOneWidget);
    await tapText(w, 'تأیید و ثبت');

    expect(l.stock(flour).qty, Qty.of(40));
    expect(l.stock(sugar).qty, Qty.of(16));
    expect(l.stock(cake).qty, Qty.of(40));
    expect(l.stock(cake).averageCost, t(12500));
    expect(l.verify(), isEmpty);
  });
}
