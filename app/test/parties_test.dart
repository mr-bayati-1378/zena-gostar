import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zena_gostar/app.dart';
import 'package:zena_gostar/app_state.dart';
import 'package:zena_gostar/core/business.dart';
import 'package:zena_gostar/core/money.dart';
import 'package:zena_gostar/core/quantity.dart';
import 'package:zena_gostar/data/profile_store.dart';
import 'package:zena_gostar/ledger/drafts.dart';
import 'package:zena_gostar/ledger/ledger.dart';
import 'package:zena_gostar/ui/parties_screen.dart';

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
  await t.enterText(field, value);
  await t.pump();
}

Future<AppController> shop() async {
  final app = await AppController.load(MemoryProfileStore());
  await app.createBusiness(
    name: 'فروشگاه رضایی',
    kind: BusinessKind.retail,
    capabilities: kindPresets[BusinessKind.retail]!,
    unit: MoneyUnit.toman,
  );
  return app;
}

void main() {
  testWidgets('طرف حساب: فروش نسیه ← دیدن طلب ← پول گرفتم ← ریز حساب', (
    w,
  ) async {
    w.view.physicalSize = const Size(390, 2200) * 2;
    w.view.devicePixelRatio = 2;
    addTearDown(w.view.reset);
    final app = await shop();
    final l = app.ledger;
    final rice = l.addItem(name: 'برنج', unit: 'کیسه', salePrice: t(600000));
    l.post(
      OpeningStockDraft(
        lines: [CostLine(itemId: rice, qty: Qty.of(10), unitCost: t(450000))],
      ),
    );
    final ali = l.addParty(name: 'علی احمدی', phone: '09121234567');
    l.post(
      SaleDraft(
        lines: [
          InvoiceLine(itemId: rice, qty: Qty.of(2), unitPrice: t(600000)),
        ],
        payments: const [],
        partyId: ali,
      ),
    );
    await w.pumpWidget(ZenaApp(controller: app));

    expect(find.textContaining('طلب ۱٬۲۰۰٬۰۰۰ تومان'), findsOneWidget);
    await tapText(w, 'طرف حساب‌ها');
    expect(find.text('طلب تو از دیگران'), findsOneWidget);
    await tapText(w, 'علی احمدی');
    expect(find.text('از او طلب داری'), findsOneWidget);
    expect(find.text('۱٬۲۰۰٬۰۰۰ تومان'), findsOneWidget);

    await tapText(w, 'پول گرفتم از او');
    await fill(w, 'مبلغ', '500000');
    await tapText(w, 'ادامه');
    expect(
      find.textContaining('طلب تو از علی احمدی ۵۰۰٬۰۰۰ تومان کم می‌شود'),
      findsOneWidget,
    );
    await tapText(w, 'تأیید و ثبت');
    expect(l.partyBalance(ali), t(700000));
    expect(l.verify(), isEmpty);
  });

  testWidgets('مغایرت‌گیری: صورتحساب او با دفتر ما مقایسه می‌شود', (w) async {
    w.view.physicalSize = const Size(390, 2200) * 2;
    w.view.devicePixelRatio = 2;
    addTearDown(w.view.reset);
    final app = await shop();
    final l = app.ledger;
    final rice = l.addItem(name: 'برنج', unit: 'کیسه', salePrice: t(600000));
    l.post(
      OpeningStockDraft(
        lines: [CostLine(itemId: rice, qty: Qty.of(10), unitCost: t(450000))],
      ),
    );
    final ali = l.addParty(name: 'علی احمدی');
    l.post(
      SaleDraft(
        lines: [
          InvoiceLine(itemId: rice, qty: Qty.of(2), unitPrice: t(600000)),
        ],
        payments: const [],
        partyId: ali,
      ),
    );
    l.post(ReceiveDraft(payments: [Settlement.cash(t(500000))], partyId: ali));
    final today = DateTime.now();

    await w.pumpWidget(
      AppScope(
        controller: app,
        child: MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: ReconcileScreen(
              partyId: ali,
              initialTheirs: [
                // او خرید را ثبت کرده ولی پرداختش را ۴۰۰ هزار نوشته، و یک
                // پرداخت دیگر هم دارد که در دفتر ما نیست.
                CounterpartEntry(
                  date: today,
                  amount: t(1200000),
                  ref: 'فاکتور ۱۲',
                ),
                CounterpartEntry(date: today, amount: t(-400000)),
                CounterpartEntry(
                  date: today.subtract(const Duration(days: 20)),
                  amount: t(-100000),
                  ref: 'واریز کارت',
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await w.pumpAndSettle();
    expect(find.text('اختلاف'), findsOneWidget);
    expect(find.text('مبلغ فرق دارد'), findsOneWidget);
    expect(find.text('فقط در صورتحساب او هست'), findsOneWidget);
    expect(find.text('واریز کارت'), findsOneWidget);
    expect(find.textContaining('۱ سطر یکسان بود'), findsOneWidget);
  });
}
