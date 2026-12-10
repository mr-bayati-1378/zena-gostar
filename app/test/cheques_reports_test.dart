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

Money t(int toman) => Money.fromToman(toman);

Future<void> tapText(WidgetTester t, String text) async {
  await t.scrollUntilVisible(
    find.text(text),
    200,
    scrollable: find.byType(Scrollable).last,
  );
  await Scrollable.ensureVisible(
    t.element(find.text(text).first),
    alignment: 0.5,
  );
  await t.pump();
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
  testWidgets('فروش با چک ← به بانک دادم ← پاس شد ← گزارش سود', (w) async {
    w.view.physicalSize = const Size(390, 2400) * 2;
    w.view.devicePixelRatio = 2;
    addTearDown(w.view.reset);
    final app = await AppController.load(MemoryProfileStore());
    await app.createBusiness(
      name: 'پخش رضایی',
      kind: BusinessKind.wholesale,
      capabilities: kindPresets[BusinessKind.wholesale]!,
      unit: MoneyUnit.toman,
    );
    final l = app.ledger;
    final rice = l.addItem(name: 'برنج', unit: 'کیسه', salePrice: t(600000));
    l.post(
      OpeningStockDraft(
        lines: [CostLine(itemId: rice, qty: Qty.of(10), unitCost: t(450000))],
      ),
    );
    final ali = l.addParty(name: 'علی احمدی');
    await w.pumpWidget(ZenaApp(controller: app));

    await tapText(w, 'فروختم');
    await tapText(w, 'افزودن کالا');
    await tapText(w, 'برنج');
    await fill(w, 'چند کیسه؟', '2');
    await tapText(w, 'افزودن');
    await tapText(w, 'چک گرفتم');
    await tapText(w, 'انتخاب کن');
    await tapText(w, 'علی احمدی');
    await fill(w, 'شماره چک', '445566');
    await fill(w, 'بانک', 'ملت');
    await tapText(w, 'ادامه');
    expect(find.textContaining('تاریخ چک را مثل'), findsOneWidget);
    await fill(w, 'تاریخ چک', '۱۴۰۵/۱۱/۲۰');
    await tapText(w, 'ادامه');
    expect(
      find.textContaining('چک ۱٬۲۰۰٬۰۰۰ تومان از علی احمدی'),
      findsOneWidget,
    );
    await tapText(w, 'تأیید و ثبت');

    expect(l.partyBalance(ali), Money.zero, reason: 'چک طلب را صفر کرده');
    expect(l.balance(SysAccount.notesReceivable), t(1200000));

    await tapText(w, 'چک‌ها');
    expect(find.text('چک‌هایی که گرفته‌ای'), findsOneWidget);
    await tapText(w, 'علی احمدی');
    await tapText(w, 'به بانک دادم');
    await w.tap(find.text('بله، ثبت کن'));
    await w.pumpAndSettle();
    expect(l.balance(SysAccount.chequesInCollection), t(1200000));
    await tapText(w, 'پاس شد');
    await w.tap(find.text('بله، ثبت کن'));
    await w.pumpAndSettle();
    expect(l.balance(SysAccount.bank), t(1200000));
    expect(find.text('چه شد؟'), findsNothing, reason: 'چک بسته شد');

    w.state<NavigatorState>(find.byType(Navigator)).popUntil((r) => r.isFirst);
    await w.pumpAndSettle();
    await tapText(w, 'گزارش‌ها');
    expect(find.text('سود'), findsOneWidget);
    expect(find.text('۳۰۰٬۰۰۰ تومان'), findsOneWidget);
    expect(find.text('حالت حسابدار'), findsNothing);

    l.accountantMode = true;
    app.ledgerChanged();
    await w.pumpAndSettle();
    await tapText(w, 'تراز آزمایشی و ترازنامه');
    expect(find.text('دفترها تراز و سالم‌اند'), findsOneWidget);
    expect(l.verify(), isEmpty);
  });

  testWidgets('تنظیمات: مالیات روشن می‌شود و روی فاکتور می‌آید', (w) async {
    w.view.physicalSize = const Size(390, 3200) * 2;
    w.view.devicePixelRatio = 2;
    addTearDown(w.view.reset);
    final app = await AppController.load(MemoryProfileStore());
    await app.createBusiness(
      name: 'فروشگاه',
      kind: BusinessKind.retail,
      capabilities: kindPresets[BusinessKind.retail]!,
      unit: MoneyUnit.toman,
    );
    final l = app.ledger;
    final rice = l.addItem(name: 'برنج', unit: 'کیسه', salePrice: t(100000));
    l.post(
      OpeningStockDraft(
        lines: [CostLine(itemId: rice, qty: Qty.of(5), unitCost: t(80000))],
      ),
    );
    await w.pumpWidget(ZenaApp(controller: app));

    await w.tap(find.byTooltip('تنظیمات'));
    await w.pumpAndSettle();
    await tapText(w, 'مالیات ارزش افزوده');
    expect(l.vatEnabled, isTrue);
    expect(find.textContaining('۱۰ درصد روی فاکتورها'), findsOneWidget);
    await tapText(w, 'صندوق و حساب‌های بانکی');
    await fill(w, 'اسم حساب', 'کارت‌خوان ملت');
    await tapText(w, 'افزودن حساب');
    expect(l.moneyAccounts().map((a) => a.name), contains('کارت‌خوان ملت'));
    w.state<NavigatorState>(find.byType(Navigator)).popUntil((r) => r.isFirst);
    await w.pumpAndSettle();

    await tapText(w, 'فروختم');
    await tapText(w, 'افزودن کالا');
    await tapText(w, 'برنج');
    await tapText(w, 'افزودن');
    expect(find.textContaining('جمع ۱۱۰٬۰۰۰ تومان'), findsOneWidget);
    await tapText(w, 'ادامه');
    expect(find.text('مالیات ارزش افزوده'), findsOneWidget);
    await tapText(w, 'تأیید و ثبت');
    expect(l.balance(SysAccount.vatPayable), t(10000));
    expect(l.verify(), isEmpty);
  });
}
