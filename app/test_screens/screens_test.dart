// عکس صفحه‌ها با فونت و آیکون واقعی، در اندازه گوشی و دسکتاپ.
// اجرا:  flutter test test_screens --update-goldens
// خروجی: test_screens/out/*.png  (جزو تست‌های عادی نیست)
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zena_gostar/app.dart';
import 'package:zena_gostar/app_state.dart';
import 'package:zena_gostar/ui/events_screen.dart';
import 'package:zena_gostar/assistant/assistant.dart';
import 'package:zena_gostar/core/business.dart';
import 'package:zena_gostar/core/money.dart';
import 'package:zena_gostar/core/quantity.dart';
import 'package:zena_gostar/data/profile_store.dart';
import 'package:zena_gostar/ledger/drafts.dart';
import 'package:zena_gostar/ledger/chart.dart';
import 'package:zena_gostar/ledger/ledger.dart';
import 'package:zena_gostar/ui/cheques_screen.dart';
import 'package:zena_gostar/ui/parties_screen.dart';
import 'package:zena_gostar/ui/reports_screen.dart';

Future<void> _loadFonts() async {
  final vaz = FontLoader('Vazirmatn');
  for (final w in ['Regular', 'Medium', 'Bold']) {
    vaz.addFont(rootBundle.load('assets/fonts/Vazirmatn-FD-$w.ttf'));
  }
  await vaz.load();
  await (FontLoader('packages/lucide_icons_flutter/Lucide')..addFont(
        rootBundle.load('packages/lucide_icons_flutter/assets/lucide.ttf'),
      ))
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
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('out/$device-$name.png'),
      );
    }

    Future<void> tap(WidgetTester t, String text) async {
      // تا وقتی متن ساخته نشده پایین برو (متن ممکن است بیش از یک بار روی صفحه باشد)
      for (var i = 0; i < 50 && find.text(text).evaluate().isEmpty; i++) {
        await t.drag(find.byType(Scrollable).last, const Offset(0, -200));
        await t.pump();
      }
      await Scrollable.ensureVisible(
        t.element(find.text(text).first),
        alignment: 0.5,
      );
      await t.pump();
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
      await t.enterText(
        find.byType(TextField),
        ConnectionCode.encode(a.profile!),
      );
      await shot(t, '9-join');
      await tap(t, 'وصل شو');
      await shot(t, '10-home-services');
    });

    testWidgets('$device: کالاها و انبار', (t) async {
      await setSize(t);
      final app = await AppController.load(MemoryProfileStore());
      await app.createBusiness(
        name: 'فروشگاه رضایی',
        kind: BusinessKind.retail,
        capabilities: kindPresets[BusinessKind.retail]!,
        unit: MoneyUnit.toman,
      );
      final l = app.ledger;
      final t0 = DateTime.utc(2026, 12, 1, 8);
      void item(
        String name,
        String unit,
        int buy,
        int sell,
        String qty, {
        String? min,
      }) {
        final id = l.addItem(
          name: name,
          unit: unit,
          purchasePrice: Money.fromToman(buy),
          salePrice: Money.fromToman(sell),
          minStock: min == null ? null : Qty.tryParse(min),
        );
        l.post(
          OpeningStockDraft(
            lines: [
              CostLine(
                itemId: id,
                qty: Qty.tryParse(qty)!,
                unitCost: Money.fromToman(buy),
              ),
            ],
            occurredAt: t0,
          ),
        );
      }

      item('برنج طارم هاشمی', 'کیلو', 98000, 125000, '84.5', min: '20');
      item('روغن سرخ‌کردنی ۱٫۵ لیتری', 'عدد', 210000, 245000, '6', min: '10');
      item('چای کله‌مورچه ۵۰۰ گرمی', 'بسته', 185000, 220000, '32');
      item('شکر سفید', 'کیلو', 52000, 64000, '140');
      item('رب گوجه ۸۰۰ گرمی', 'عدد', 89000, 105000, '3', min: '12');
      final rice = l.items(query: 'برنج').single.id;
      l.post(
        SaleDraft(
          lines: [
            InvoiceLine(
              itemId: rice,
              qty: Qty.of(12),
              unitPrice: Money.fromToman(125000),
            ),
          ],
          payments: [Settlement.cash(Money.fromToman(1500000))],
          occurredAt: DateTime.utc(2026, 12, 8, 10),
        ),
      );
      app.ledgerChanged();

      await t.pumpWidget(ZenaApp(controller: app, now: DateTime(2026, 12, 10)));
      await shot(t, '11-home-stock');
      await tap(t, 'کالاها و انبار');
      await shot(t, '12-inventory');
      await tap(t, 'برنج طارم هاشمی');
      await shot(t, '13-item');
      await tap(t, 'شمردم؛ موجودی را درست کن');
      await t.enterText(find.byType(TextField), '70');
      await shot(t, '14-count');
      t.state<NavigatorState>(find.byType(Navigator)).pop();
      await t.pumpAndSettle();
      t.state<NavigatorState>(find.byType(Navigator)).pop();
      await t.pumpAndSettle();
      await tap(t, 'کالای تازه');
      await shot(t, '15-item-form');
    });

    testWidgets('$device: رویدادها و طرف حساب‌ها', (t) async {
      await setSize(t);
      final app = await AppController.load(MemoryProfileStore());
      await app.createBusiness(
        name: 'فروشگاه رضایی',
        kind: BusinessKind.retail,
        capabilities: kindPresets[BusinessKind.retail]!,
        unit: MoneyUnit.toman,
      );
      final l = app.ledger;
      Money tm(int v) => Money.fromToman(v);
      final rice = l.addItem(
        name: 'برنج طارم هاشمی',
        unit: 'کیلو',
        purchasePrice: tm(98000),
        salePrice: tm(125000),
      );
      final oil = l.addItem(
        name: 'روغن سرخ‌کردنی ۱٫۵ لیتری',
        unit: 'عدد',
        purchasePrice: tm(210000),
        salePrice: tm(245000),
      );
      final alborz = l.addParty(name: 'پخش البرز', phone: '02155667788');
      final ahmadi = l.addParty(name: 'خانم احمدی', phone: '09121234567');
      l.addParty(name: 'رستوران شب‌های تهران');
      final d1 = DateTime(2026, 11, 28, 10), d2 = DateTime(2026, 12, 5, 16);
      final today = DateTime(2026, 12, 10, 9, 30);
      l.post(
        PurchaseDraft(
          lines: [
            InvoiceLine(itemId: rice, qty: Qty.of(100), unitPrice: tm(98000)),
            InvoiceLine(itemId: oil, qty: Qty.of(24), unitPrice: tm(210000)),
          ],
          payments: [Settlement.bank(tm(5000000))],
          partyId: alborz,
          occurredAt: d1,
        ),
      );
      l.post(
        SaleDraft(
          lines: [
            InvoiceLine(itemId: rice, qty: Qty.of(20), unitPrice: tm(125000)),
          ],
          payments: const [],
          partyId: ahmadi,
          occurredAt: d2,
        ),
      );
      l.post(
        ReceiveDraft(
          payments: [Settlement.cash(tm(1000000))],
          partyId: ahmadi,
          occurredAt: today,
        ),
      );
      l.post(
        SaleDraft(
          lines: [
            InvoiceLine(itemId: rice, qty: Qty.of(3), unitPrice: tm(125000)),
            InvoiceLine(itemId: oil, qty: Qty.of(2), unitPrice: tm(245000)),
          ],
          payments: [Settlement.cash(tm(865000))],
          occurredAt: today.add(const Duration(hours: 1)),
        ),
      );
      l.post(
        ExpenseDraft(
          amount: tm(350000),
          category: ExpenseCategory.transport,
          occurredAt: today.add(const Duration(hours: 2)),
        ),
      );
      app.ledgerChanged();

      await t.pumpWidget(ZenaApp(controller: app, now: DateTime(2026, 12, 10)));
      await shot(t, '21-home-events');
      await tap(t, 'فروختم');
      await tap(t, 'افزودن کالا');
      await shot(t, '22-item-picker');
      await tap(t, 'برنج طارم هاشمی');
      await shot(t, '23-line');
      await tap(t, 'افزودن');
      await tap(t, 'نسیه');
      await tap(t, 'انتخاب کن');
      await tap(t, 'خانم احمدی');
      await shot(t, '24-sale-form');
      await tap(t, 'ادامه');
      await shot(t, '25-confirm');
      t
          .state<NavigatorState>(find.byType(Navigator))
          .popUntil((r) => r.isFirst);
      await t.pumpAndSettle();
      await tap(t, 'طرف حساب‌ها');
      await shot(t, '26-parties');
      await tap(t, 'خانم احمدی');
      await shot(t, '27-party');
      await tap(t, 'مغایرت‌گیری با صورتحساب او');
      await shot(t, '28-reconcile-start');
      t.state<NavigatorState>(find.byType(Navigator)).pop();
      await t.pumpAndSettle();
      t
          .state<NavigatorState>(find.byType(Navigator))
          .push(
            MaterialPageRoute<void>(
              builder: (_) => ReconcileScreen(
                partyId: ahmadi,
                initialTheirs: [
                  CounterpartEntry(
                    date: d2,
                    amount: tm(2500000),
                    ref: 'فاکتور ۱۱۸',
                  ),
                  CounterpartEntry(date: today, amount: tm(-900000)),
                  CounterpartEntry(
                    date: DateTime(2026, 12, 7),
                    amount: tm(-200000),
                    ref: 'کارت به کارت',
                  ),
                ],
              ),
            ),
          );
      await shot(t, '29-reconcile');
      t
          .state<NavigatorState>(find.byType(Navigator))
          .popUntil((r) => r.isFirst);
      await t.pumpAndSettle();
      await tap(t, 'خرج کردم');
      await shot(t, '30-expense');
    });

    testWidgets('$device: چک‌ها و گزارش‌ها', (t) async {
      await setSize(t);
      final app = await AppController.load(MemoryProfileStore());
      await app.createBusiness(
        name: 'پخش مواد غذایی رضایی',
        kind: BusinessKind.wholesale,
        capabilities: kindPresets[BusinessKind.wholesale]!,
        unit: MoneyUnit.toman,
      );
      final l = app.ledger;
      Money tm(int v) => Money.fromToman(v);
      final now = DateTime(2026, 12, 10, 12);
      final rice = l.addItem(
        name: 'برنج طارم هاشمی',
        unit: 'کیسه',
        purchasePrice: tm(980000),
        salePrice: tm(1250000),
      );
      final alborz = l.addParty(name: 'پخش البرز');
      final ahmadi = l.addParty(name: 'سوپرمارکت احمدی');
      final karimi = l.addParty(name: 'فروشگاه کریمی');
      l.post(
        OwnerDraft(
          amount: tm(80000000),
          withdraw: false,
          occurredAt: DateTime(2026, 11, 22),
        ),
      );
      l.post(
        PurchaseDraft(
          lines: [
            InvoiceLine(itemId: rice, qty: Qty.of(100), unitPrice: tm(980000)),
          ],
          payments: [
            Settlement.cash(tm(30000000)),
            NewCheque(
              number: '771203',
              bank: 'ملت',
              dueDate: DateTime(2027, 1, 5),
              amount: tm(40000000),
            ),
          ],
          partyId: alborz,
          occurredAt: DateTime(2026, 11, 24),
        ),
      );
      l.post(
        SaleDraft(
          lines: [
            InvoiceLine(itemId: rice, qty: Qty.of(30), unitPrice: tm(1250000)),
          ],
          payments: [
            NewCheque(
              number: '120045',
              bank: 'صادرات',
              dueDate: DateTime(2026, 12, 14),
              amount: tm(20000000),
            ),
          ],
          partyId: ahmadi,
          occurredAt: DateTime(2026, 11, 27),
        ),
      );
      l.post(
        SaleDraft(
          lines: [
            InvoiceLine(itemId: rice, qty: Qty.of(20), unitPrice: tm(1250000)),
          ],
          payments: [
            Settlement.bank(tm(10000000)),
            NewCheque(
              number: '558812',
              bank: 'تجارت',
              dueDate: DateTime(2026, 12, 8),
              amount: tm(15000000),
            ),
          ],
          partyId: karimi,
          occurredAt: DateTime(2026, 12, 2),
        ),
      );
      l.post(
        ExpenseDraft(
          amount: tm(4500000),
          category: ExpenseCategory.rent,
          occurredAt: DateTime(2026, 12, 1),
        ),
      );
      l.post(
        ExpenseDraft(
          amount: tm(1200000),
          category: ExpenseCategory.transport,
          occurredAt: DateTime(2026, 12, 3),
        ),
      );
      l.accountantMode = true;
      app.ledgerChanged();

      await t.pumpWidget(ZenaApp(controller: app, now: now));
      await shot(t, '31-home-wholesale');
      t
          .state<NavigatorState>(find.byType(Navigator))
          .push(
            MaterialPageRoute<void>(builder: (_) => ChequesScreen(now: now)),
          );
      await shot(t, '32-cheques');
      await tap(t, 'فروشگاه کریمی');
      await shot(t, '33-cheque');
      t
          .state<NavigatorState>(find.byType(Navigator))
          .popUntil((r) => r.isFirst);
      await t.pumpAndSettle();
      t
          .state<NavigatorState>(find.byType(Navigator))
          .push(
            MaterialPageRoute<void>(builder: (_) => ReportsScreen(now: now)),
          );
      await shot(t, '34-reports');
      await tap(t, 'تراز آزمایشی و ترازنامه');
      await shot(t, '35-accountant');
      t
          .state<NavigatorState>(find.byType(Navigator))
          .popUntil((r) => r.isFirst);
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('تنظیمات'));
      await t.pumpAndSettle();
      await t.scrollUntilVisible(
        find.text('حالت حسابدار'),
        300,
        scrollable: find.byType(Scrollable).last,
      );
      await shot(t, '36-settings');
    });

    testWidgets('$device: دستیار و همگام‌سازی', (t) async {
      await setSize(t);
      final fake = _ShotAssistant();
      final app = await AppController.load(
        MemoryProfileStore(),
        assistant: fake,
      );
      await app.createBusiness(
        name: 'فروشگاه رضایی',
        kind: BusinessKind.retail,
        capabilities: kindPresets[BusinessKind.retail]!,
        unit: MoneyUnit.toman,
      );
      final l = app.ledger;
      final rice = l.addItem(
        name: 'برنج طارم هاشمی',
        unit: 'کیلو',
        salePrice: Money.fromToman(125000),
      );
      l.post(
        OpeningStockDraft(
          lines: [
            CostLine(
              itemId: rice,
              qty: Qty.of(80),
              unitCost: Money.fromToman(98000),
            ),
          ],
        ),
      );
      l.addParty(name: 'خانم احمدی');
      app.ledgerChanged();
      await t.pumpWidget(ZenaApp(controller: app, now: DateTime(2026, 12, 10)));
      await shot(t, '41-home');
      await tap(t, 'به دستیار بگو');
      await t.enterText(
        find.byType(TextField).first,
        'دو کیلو و نیم برنج و یک ماکارونی به خانم احمدی نسیه دادم',
      );
      await shot(t, '42-assistant');
      await tap(t, 'بفرست');
      await shot(t, '43-assistant-draft');
      t
          .state<NavigatorState>(find.byType(Navigator))
          .popUntil((r) => r.isFirst);
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('تنظیمات'));
      await t.pumpAndSettle();
      await tap(t, 'همگام‌سازی');
      await shot(t, '44-sync-off');
    });

    testWidgets('$device: برگشت و تولید', (t) async {
      await setSize(t);
      final app = await AppController.load(MemoryProfileStore());
      await app.createBusiness(
        name: 'شیرینی‌پزی رضایی',
        kind: BusinessKind.production,
        capabilities: kindPresets[BusinessKind.production]!,
        unit: MoneyUnit.toman,
      );
      final l = app.ledger;
      final flour = l.addItem(name: 'آرد', unit: 'کیلو');
      final sugar = l.addItem(name: 'شکر', unit: 'کیلو');
      final cake = l.addItem(
        name: 'کیک یزدی',
        unit: 'عدد',
        salePrice: Money.fromToman(18000),
      );
      l.post(
        OpeningStockDraft(
          lines: [
            CostLine(
              itemId: flour,
              qty: Qty.of(50),
              unitCost: Money.fromToman(30000),
            ),
            CostLine(
              itemId: sugar,
              qty: Qty.of(20),
              unitCost: Money.fromToman(50000),
            ),
            CostLine(
              itemId: cake,
              qty: Qty.of(100),
              unitCost: Money.fromToman(12500),
            ),
          ],
        ),
      );
      final customer = l.addParty(name: 'کافه نارنج');
      final sale = l.post(
        SaleDraft(
          lines: [
            InvoiceLine(
              itemId: cake,
              qty: Qty.of(60),
              unitPrice: Money.fromToman(18000),
            ),
          ],
          payments: const [],
          partyId: customer,
        ),
      );
      app.ledgerChanged();
      await t.pumpWidget(ZenaApp(controller: app, now: DateTime(2026, 12, 10)));
      await tap(t, 'تولید کردم');
      await tap(t, 'انتخاب محصول');
      await tap(t, 'کیک یزدی');
      await t.enterText(find.byType(TextField).first, '40');
      await tap(t, 'افزودن ماده');
      await tap(t, 'آرد');
      await t.enterText(find.byType(TextField).last, '10');
      await tap(t, 'تأیید');
      await tap(t, 'ماده دیگر');
      await tap(t, 'شکر');
      await t.enterText(find.byType(TextField).last, '4');
      await shot(t, '45-produce-qty');
      await tap(t, 'تأیید');
      await shot(t, '46-produce');
      await tap(t, 'ادامه');
      await shot(t, '47-produce-confirm');
      final nav = t.state<NavigatorState>(find.byType(Navigator));
      nav.popUntil((r) => r.isFirst);
      nav.push(
        MaterialPageRoute<void>(builder: (_) => EventScreen(eventId: sale.id)),
      );
      await t.pumpAndSettle();
      await shot(t, '48-sale-event');
      await tap(t, 'مشتری جنس را پس آورد');
      await shot(t, '49-return');
      await tap(t, 'ادامه');
      await shot(t, '50-return-confirm');
    });
  }
}

class _ShotAssistant implements AssistantClient {
  @override
  Future<AssistantIntent> ask(
    String text,
    Map<String, Object?> context,
  ) async => const AssistantIntent({
    'kind': 'sale',
    'party': 'خانم احمدی',
    'lines': [
      {'item': 'برنج طارم هاشمی', 'qty': 2.5},
      {'item': 'ماکارونی', 'qty': 1},
    ],
    'payment': 'credit',
  });

  @override
  Future<AssistantIntent> invoicePhoto(
    List<int> bytes,
    String fileName,
    Map<String, Object?> context,
  ) async => const AssistantIntent({'kind': 'unclear'});

  @override
  Future<List<CounterpartEntry>> statement(
    List<int> bytes,
    String fileName,
  ) async => const [];
}
