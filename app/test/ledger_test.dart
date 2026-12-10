import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:zena_gostar/core/money.dart';
import 'package:zena_gostar/core/quantity.dart';
import 'package:zena_gostar/data/database.dart';
import 'package:zena_gostar/ledger/chart.dart';
import 'package:zena_gostar/ledger/drafts.dart';
import 'package:zena_gostar/ledger/ledger.dart';

Money t(int toman) => Money.fromToman(toman);
Money r(int rial) => Money.fromRial(rial);
Qty q(num n) => Qty.tryParse('$n')!;
InvoiceLine il(String item, num qty, Money price, {Discount? discount}) =>
    InvoiceLine(
      itemId: item,
      qty: q(qty),
      unitPrice: price,
      discount: discount,
    );
List<Settlement> cash(int toman) => [Settlement.cash(t(toman))];
Matcher fails(String text) => throwsA(
  isA<LedgerException>().having((e) => e.message, 'message', contains(text)),
);

void main() {
  late Ledger l;
  late String rice, supplier, customer;
  var now = DateTime.utc(2026, 12, 10, 9);

  setUp(() {
    now = DateTime.utc(2026, 12, 10, 9);
    l = Ledger.open(
      openLedgerDbInMemory(),
      deviceId: 'device-A',
      clock: () => now,
    );
    rice = l.addItem(
      name: 'برنج ۱۰ کیلویی',
      unit: 'کارتن',
      salePrice: t(600000),
    );
    supplier = l.addParty(name: 'پخش البرز');
    customer = l.addParty(name: 'آقای رضایی');
  });

  tearDown(() {
    expect(l.verify(), isEmpty, reason: 'دفاتر باید همیشه سالم بمانند');
    expect(l.trialBalance().isBalanced, isTrue);
    expect(l.balanceSheet().isBalanced, isTrue);
  });

  void stockUp(
    String item,
    num qty,
    int unitToman, {
    String wh = mainWarehouseId,
  }) => l.post(
    PurchaseDraft(
      lines: [il(item, qty, t(unitToman))],
      payments: cash(unitToman * qty.toInt()),
      warehouseId: wh,
    ),
  );

  group('خریدم', () {
    test('خرید نسیه: انبار بالا می‌رود، به فروشنده بدهکار می‌شویم', () {
      l.post(
        PurchaseDraft(
          lines: [il(rice, 10, t(450000))],
          payments: cash(2000000),
          partyId: supplier,
        ),
      );
      expect(l.stock(rice).qty, Qty.of(10));
      expect(l.stock(rice).averageCost, t(450000));
      expect(l.balance(SysAccount.cash), t(-2000000));
      expect(l.partyBalance(supplier), t(-2500000));
    });

    test('نسیه بدون فروشنده و پرداخت بیشتر از جمع رد می‌شوند', () {
      expect(
        () => l.post(
          PurchaseDraft(lines: [il(rice, 1, t(100))], payments: cash(50)),
        ),
        fails('فروشنده را مشخص کن'),
      );
      expect(
        () => l.post(
          PurchaseDraft(lines: [il(rice, 1, t(100))], payments: cash(200)),
        ),
        fails('بیشتر'),
      );
    });

    test('کرایه حمل روی بهای کالاها سرشکن می‌شود', () {
      final oil = l.addItem(name: 'روغن', unit: 'عدد');
      l.post(
        PurchaseDraft(
          lines: [il(rice, 1, r(3000)), il(oil, 1, r(1000))],
          additions: r(1000),
          payments: [Settlement.cash(r(5000))],
        ),
      );
      expect(l.stock(rice).value, r(3750));
      expect(l.stock(oil).value, r(1250));
    });
  });

  group('فروختم', () {
    setUp(() => stockUp(rice, 10, 450000));

    test('فروش نقدی: انبار کم می‌شود، فروش و سود ثبت می‌شود', () {
      l.post(
        SaleDraft(lines: [il(rice, 4, t(600000))], payments: cash(2400000)),
      );
      expect(l.balance(SysAccount.sales), t(2400000));
      expect(l.balance(SysAccount.cogs), t(1800000));
      expect(l.profit(), t(600000));
      expect(l.stock(rice).qty, Qty.of(6));
      expect(l.balance(SysAccount.inventory), t(2700000));
    });

    test('فروش بیشتر از موجودی رد می‌شود، مگر کاربر هشدار را تأیید کند', () {
      expect(
        () => l.post(
          SaleDraft(lines: [il(rice, 12, t(600000))], payments: cash(7200000)),
        ),
        fails('کافی نیست'),
      );
      expect(l.stock(rice).qty, Qty.of(10));
      final ok = l.post(
        SaleDraft(
          lines: [il(rice, 12, t(600000))],
          payments: cash(7200000),
          allowNegativeStock: true,
        ),
      );
      expect(ok.warnings.single, contains('کافی نیست'));
      expect(l.stock(rice).qty, Qty.of(-2));
      expect(
        l.balance(SysAccount.cogs),
        t(5400000),
        reason: 'کسری به آخرین بهای خرید',
      );
    });

    test('فروش نسیه: طلبکار می‌شویم؛ «پول گرفتم» طلب را صفر می‌کند', () {
      l.post(
        SaleDraft(
          lines: [il(rice, 2, t(600000))],
          payments: cash(200000),
          partyId: customer,
        ),
      );
      expect(l.partyBalance(customer), t(1000000));
      l.post(
        ReceiveDraft(
          payments: [Settlement.bank(t(1000000))],
          partyId: customer,
        ),
      );
      expect(l.partyBalance(customer), Money.zero);
      expect(l.balance(SysAccount.bank), t(1000000));
    });

    test('تسویه ترکیبی: نقد + کارت + چک', () {
      final e = l.post(
        SaleDraft(
          lines: [il(rice, 3, t(600000))],
          partyId: customer,
          payments: [
            Settlement.cash(t(500000)),
            Settlement.bank(t(300000)),
            NewCheque(
              number: '۱۲۳۴۵۶',
              bank: 'ملت',
              dueDate: DateTime.utc(2027, 1, 10),
              amount: t(1000000),
            ),
          ],
        ),
      );
      expect(e.seq, 1);
      expect(
        l.partyBalance(customer),
        Money.zero,
        reason: 'چکی که گرفتیم طلب را کم کرد',
      );
      expect(l.balance(SysAccount.notesReceivable), t(1000000));
      expect(l.cheques(partyId: customer).single.status, 'inHand');
    });

    test('سقف اعتبار مشتری فقط هشدار می‌دهد', () {
      l.updateParty(customer, creditLimit: t(500000));
      final e = l.post(
        SaleDraft(lines: [il(rice, 1, t(600000))], partyId: customer),
      );
      expect(e.warnings.single, contains('سقف اعتبار'));
    });
  });

  group('تخفیف و مالیات', () {
    test('تخفیف سطر و تخفیف کل: فروش ناخالص، تخفیفات جدا', () {
      stockUp(rice, 10, 400000);
      final d = SaleDraft(
        lines: [il(rice, 2, t(500000), discount: Discount.percent(10))],
        invoiceDiscount: Discount.amount(t(50000)),
        payments: cash(850000),
      );
      expect(l.preview(d).invoice!.total, t(850000).rialInt);
      l.post(d);
      expect(l.balance(SysAccount.sales), t(1000000));
      expect(l.balance(SysAccount.salesDiscounts), t(-150000));
      final inc = l.incomeStatement();
      expect(inc.netSales, t(850000));
      expect(inc.netProfit, l.profit());
    });

    test('مالیات ۱۰٪: فروش، خرید و کالای معاف', () {
      l.setVat(enabled: true, rateBp: 1000);
      final bread = l.addItem(name: 'نان', unit: 'عدد', taxExempt: true);
      l.post(
        PurchaseDraft(lines: [il(rice, 2, t(400000))], payments: cash(880000)),
      );
      expect(l.balance(SysAccount.vatReceivable), t(80000));
      expect(
        l.stock(rice).value,
        t(800000),
        reason: 'مالیات خرید جزء بهای کالا نیست',
      );
      l.openingStock(bread, 10, 1000);
      l.post(
        SaleDraft(
          lines: [il(rice, 1, t(500000)), il(bread, 2, t(2000))],
          payments: cash(554000),
        ),
      );
      expect(l.balance(SysAccount.vatPayable), t(50000));
      expect(l.vatReport().payable, t(-30000));
    });

    test('تخفیف بیشتر از مبلغ رد می‌شود', () {
      expect(
        () => l.preview(
          SaleDraft(
            lines: [il(rice, 1, t(100), discount: Discount.amount(t(200)))],
          ),
        ),
        fails('تخفیف'),
      );
    });
  });

  group('میانگین موزون', () {
    test('دو خرید با قیمت متفاوت → بهای میانگین', () {
      final nut = l.addItem(name: 'پسته', unit: 'کیلو');
      stockUp(nut, 10, 100);
      stockUp(nut, 10, 130);
      expect(l.stock(nut).averageCost, t(115));
      l.post(SaleDraft(lines: [il(nut, 5, t(200))], payments: cash(1000)));
      expect(l.balance(SysAccount.cogs), t(575));
    });

    test('سه واحد به ۱۰۰۰ ریال، فروش یکی‌یکی: ارزش نهایی دقیقاً صفر', () {
      final x = l.addItem(name: 'لیوان', unit: 'عدد');
      l.post(
        PurchaseDraft(
          lines: [il(x, 1, r(1000)), il(x, 2, r(0))],
          payments: [Settlement.cash(r(1000))],
        ),
      );
      final costs = <int>[];
      for (var i = 0; i < 3; i++) {
        final before = l.stock(x).value.rialInt;
        l.post(
          SaleDraft(
            lines: [il(x, 1, r(500))],
            payments: [Settlement.cash(r(500))],
          ),
        );
        costs.add(before - l.stock(x).value.rialInt);
      }
      expect(costs.reduce((a, b) => a + b), 1000);
      expect(l.stock(x).value, Money.zero);
    });

    test('مقدار اعشاری: ۲٫۵ کیلو × ۳۳٬۳۳۳ ریال = ۸۳٬۳۳۳ ریال', () {
      final meat = l.addItem(name: 'گوشت', unit: 'کیلو');
      l.post(
        PurchaseDraft(
          lines: [il(meat, 2.5, r(33333))],
          payments: [Settlement.cash(r(83333))],
        ),
      );
      expect(l.stock(meat).qty, Qty.milli(2500));
      expect(l.stock(meat).value, r(83333));
    });

    test('واحد فرعی: ۲ باکس = ۴۸ عدد', () {
      final soda = l.addItem(name: 'نوشابه', unit: 'عدد');
      l.addItemUnit(soda, 'باکس', Qty.of(24));
      expect(l.toBaseQty(soda, 'باکس', Qty.of(2)), Qty.of(48));
      expect(l.toBaseQty(soda, 'عدد', Qty.of(2)), Qty.of(2));
    });
  });

  group('چک', () {
    late String chq;
    setUp(() {
      stockUp(rice, 10, 400000);
      l.post(
        SaleDraft(
          lines: [il(rice, 2, t(500000))],
          partyId: customer,
          payments: [
            NewCheque(
              number: '۱۱',
              bank: 'ملی',
              dueDate: DateTime.utc(2026, 12, 15),
              amount: t(1000000),
            ),
          ],
        ),
      );
      chq = l.cheques(incoming: true).single.id;
    });

    test('خواباندن به حساب و وصول: پول به بانک می‌آید', () {
      l.post(ChequeActionDraft(chequeId: chq, action: ChequeAction.deposit));
      expect(l.balance(SysAccount.chequesInCollection), t(1000000));
      l.post(ChequeActionDraft(chequeId: chq, action: ChequeAction.clear));
      expect(l.balance(SysAccount.bank), t(1000000));
      expect(l.cheques().single.status, 'cleared');
      expect(l.partyBalance(customer), Money.zero);
    });

    test('برگشت چک: مشتری دوباره بدهکار می‌شود', () {
      l.post(ChequeActionDraft(chequeId: chq, action: ChequeAction.deposit));
      l.post(ChequeActionDraft(chequeId: chq, action: ChequeAction.bounce));
      expect(l.partyBalance(customer), t(1000000));
      expect(l.cheques().single.statusLabel, 'برگشتی');
    });

    test('خرج چک مشتری برای فروشنده، و برگشت خوردنش', () {
      l.post(PurchaseDraft(lines: [il(rice, 3, t(400000))], partyId: supplier));
      l.post(
        PayDraft(
          partyId: supplier,
          payments: [EndorseCheque(chequeId: chq, amount: t(1000000))],
        ),
      );
      expect(
        l.partyBalance(supplier),
        t(-200000),
        reason: 'چکی که دادیم بدهی را کم کرد',
      );
      expect(l.cheques().single.status, 'endorsed');
      expect(
        () => l.post(
          PayDraft(
            partyId: supplier,
            payments: [EndorseCheque(chequeId: chq, amount: t(1000000))],
          ),
        ),
        fails('در دست'),
      );
      l.post(ChequeActionDraft(chequeId: chq, action: ChequeAction.bounce));
      expect(l.partyBalance(customer), t(1000000));
      expect(l.partyBalance(supplier), t(-1200000));
    });

    test('چک صادره: بدهی را کم می‌کند؛ با پاس شدن از بانک کم می‌شود', () {
      l.post(PurchaseDraft(lines: [il(rice, 1, t(400000))], partyId: supplier));
      expect(l.partyBalance(supplier), t(-400000));
      l.post(
        PayDraft(
          partyId: supplier,
          payments: [
            NewCheque(
              number: '۹۰',
              bank: 'ملت',
              dueDate: DateTime.utc(2026, 12, 12),
              amount: t(400000),
            ),
          ],
        ),
      );
      expect(l.partyBalance(supplier), Money.zero);
      final out = l.cheques(incoming: false).single;
      expect(
        l.chequesDue(days: 7).map((c) => c.id),
        containsAll([chq, out.id]),
      );
      l.post(ChequeActionDraft(chequeId: out.id, action: ChequeAction.clear));
      expect(l.balance(SysAccount.bank), t(-400000));
      expect(l.balance(SysAccount.notesPayable), Money.zero);
    });

    test('چک صادره برگشت بخورد: دوباره به فروشنده بدهکاریم', () {
      l.post(
        PayDraft(
          partyId: supplier,
          payments: [
            NewCheque(
              number: '۹۱',
              bank: 'ملت',
              dueDate: DateTime.utc(2026, 12, 12),
              amount: t(300000),
            ),
          ],
        ),
      );
      final out = l.cheques(incoming: false).single;
      l.post(ChequeActionDraft(chequeId: out.id, action: ChequeAction.bounce));
      expect(l.partyBalance(supplier), Money.zero);
    });

    test('عمل نامعتبر، و برگشت عملیات چک به ترتیب درست', () {
      expect(
        () => l.post(
          ChequeActionDraft(
            chequeId: chq,
            action: ChequeAction.clear,
            accountId: 'sys:rent',
          ),
        ),
        fails('صندوق یا بانک'),
      );
      final dep = l.post(
        ChequeActionDraft(chequeId: chq, action: ChequeAction.deposit),
      );
      expect(
        () => l.post(
          ChequeActionDraft(chequeId: chq, action: ChequeAction.giveBack),
        ),
        fails('نمی‌شود'),
      );
      final sale =
          l.db.select("SELECT id FROM events WHERE kind = 'sale'").first['id']
              as String;
      expect(() => l.reverse(sale), fails('چک'));
      l.reverse(dep.id);
      expect(l.cheques().single.status, 'inHand');
      l.reverse(sale);
      expect(l.cheques().single.status, 'void');
    });
  });

  group('برگشتی‌ها', () {
    late String saleId;
    setUp(() {
      stockUp(rice, 10, 400000);
      stockUp(rice, 10, 500000); // میانگین ۴۵۰٬۰۰۰
      saleId = l
          .post(SaleDraft(lines: [il(rice, 4, t(600000))], partyId: customer))
          .id;
    });

    test('برگشت از فروش: کالا با همان بهای فروش اصلی به انبار برمی‌گردد', () {
      stockUp(rice, 10, 900000);
      l.post(
        SaleReturnDraft(lines: [il(rice, 1, t(600000))], originalId: saleId),
      );
      expect(l.partyBalance(customer), t(1800000));
      expect(l.balance(SysAccount.cogs), t(1350000));
      expect(l.incomeStatement().salesReturns, t(600000));
    });

    test(
      'بیشتر از فروخته‌شده برنمی‌گردد؛ فاکتوری که برگشتی دارد باطل نمی‌شود',
      () {
        l.post(
          SaleReturnDraft(lines: [il(rice, 3, t(600000))], originalId: saleId),
        );
        expect(
          () => l.post(
            SaleReturnDraft(
              lines: [il(rice, 2, t(600000))],
              originalId: saleId,
            ),
          ),
          fails('فقط'),
        );
        expect(() => l.reverse(saleId), fails('برگشتی'));
      },
    );

    test('برگشت از خرید: به بهای میانگین، تفاوت جدا', () {
      l.post(
        PurchaseReturnDraft(lines: [il(rice, 2, t(500000))], partyId: supplier),
      );
      expect(l.stock(rice).qty, Qty.of(14));
      expect(
        l.partyBalance(supplier),
        t(1000000),
        reason: 'فروشنده به ما بدهکار شد',
      );
      expect(l.balance(SysAccount.purchaseReturnDiff), t(-100000));
    });
  });

  group('انبارها', () {
    test('چند انبار، انتقال، و موجودی هر انبار جدا', () {
      final shop = l.addWarehouse('مغازه');
      stockUp(rice, 10, 400000);
      l.post(
        TransferDraft(
          fromWarehouseId: mainWarehouseId,
          toWarehouseId: shop,
          lines: [StockLine(rice, q(3))],
        ),
      );
      expect(l.stock(rice, warehouseId: shop).qty, Qty.of(3));
      expect(l.stock(rice, warehouseId: shop).value, t(1200000));
      expect(l.stock(rice).qty, Qty.of(10));
      expect(
        () => l.post(
          TransferDraft(
            fromWarehouseId: shop,
            toWarehouseId: mainWarehouseId,
            lines: [StockLine(rice, q(5))],
          ),
        ),
        fails('کافی نیست'),
      );
      expect(
        () => l.post(
          SaleDraft(
            lines: [il(rice, 4, r(10))],
            warehouseId: shop,
            payments: [Settlement.cash(r(40))],
          ),
        ),
        fails('مغازه'),
      );
    });

    test('انبارگردانی: کسری و اضافات', () {
      final sugar = l.addItem(name: 'شکر', unit: 'کیلو');
      stockUp(rice, 10, 400000);
      stockUp(sugar, 5, 1000);
      l.post(StockCountDraft(counts: {rice: q(8), sugar: q(6)}));
      expect(l.stock(rice).qty, Qty.of(8));
      expect(l.balance(SysAccount.stockShortage), t(800000));
      expect(l.balance(SysAccount.stockSurplus), t(1000));
      final again = l.post(StockCountDraft(counts: {rice: q(8)}));
      expect(
        l.db.select('SELECT COUNT(*) n FROM journal_lines WHERE event_id = ?', [
          again.id,
        ]).first['n'],
        0,
      );
    });

    test('ضایعات و تولید', () {
      final flour = l.addItem(name: 'آرد', unit: 'کیلو');
      final cake = l.addItem(name: 'کیک', unit: 'عدد');
      stockUp(flour, 10, 2000);
      l.post(ConsumeDraft(lines: [StockLine(flour, q(1))]));
      expect(l.balance(SysAccount.wastage), t(2000));
      l.post(
        ProduceDraft(
          inputs: [StockLine(flour, q(4))],
          outputItemId: cake,
          outputQty: q(20),
        ),
      );
      expect(l.stock(cake).value, t(8000));
      expect(l.stock(cake).averageCost, t(400));
      expect(l.stock(flour).qty, Qty.of(5));
    });

    test('کاردکس و هشدار کمبود', () {
      l.updateItem(rice, minStock: Qty.of(5));
      stockUp(rice, 10, 400000);
      l.post(
        SaleDraft(lines: [il(rice, 6, t(500000))], payments: cash(3000000)),
      );
      final k = l.kardex(rice);
      expect(k.map((e) => e.balanceQty), [Qty.of(10), Qty.of(4)]);
      expect(k.last.balanceValue, t(1600000));
      expect(l.stockList(onlyLow: true).single.itemId, rice);
    });
  });

  group('پول، هزینه، اول دوره', () {
    test('اول دوره کالا، صندوق و طرف حساب؛ سرمایه بالا می‌رود نه سود', () {
      l.openingStock(rice, 5, 400000);
      l.post(
        OpeningMoneyDraft(accountId: SysAccount.cash.id, amount: t(10000000)),
      );
      l.post(OpeningPartyDraft(partyId: customer, balance: t(300000)));
      l.post(OpeningPartyDraft(partyId: supplier, balance: t(-700000)));
      expect(l.balance(SysAccount.ownerEquity), t(11600000));
      expect(l.partyBalance(supplier), t(-700000));
      expect(l.profit(), Money.zero);
    });

    test('چند صندوق و بانک', () {
      final mellat = l.addMoneyAccount('بانک ملت', bank: true);
      final box2 = l.addMoneyAccount('صندوق شعبه');
      stockUp(rice, 2, 1000);
      l.post(
        SaleDraft(
          lines: [il(rice, 2, t(2000))],
          payments: [Settlement.bank(t(4000), accountId: mellat)],
        ),
      );
      expect(l.balanceOf(mellat), t(4000));
      expect(l.balance(SysAccount.bank), t(4000), reason: 'جمع زیرحساب‌ها');
      expect(
        l.moneyAccounts().map((a) => a.id),
        containsAll([mellat, box2, SysAccount.cash.id]),
      );
    });

    test('خرج با دسته دلخواه، و قبض نپرداخته', () {
      final ads = l.addAccount(
        name: 'تبلیغات',
        parentId: SysAccount.expenses.id,
      );
      l.post(OwnerDraft(amount: t(1000000), withdraw: false));
      l.post(ExpenseDraft(amount: t(200000), accountId: ads));
      final electric = l.addParty(name: 'اداره برق');
      l.post(
        ExpenseDraft(
          amount: t(50000),
          category: ExpenseCategory.utilities,
          payments: [],
          partyId: electric,
        ),
      );
      expect(l.incomeStatement().expenses, {
        'آب، برق، گاز، تلفن': t(50000),
        'تبلیغات': t(200000),
      });
      expect(l.partyBalance(electric), t(-50000));
      expect(
        () =>
            l.post(ExpenseDraft(amount: t(1), accountId: SysAccount.sales.id)),
        fails('مناسب نیست'),
      );
    });

    test('کار انجام دادم با مالیات، و برداشت صاحب کار', () {
      l.setVat(enabled: true);
      l.post(ServiceDraft(amount: t(100000), partyId: customer));
      expect(l.partyBalance(customer), t(110000));
      l.post(OwnerDraft(amount: t(5000), withdraw: true));
      expect(
        l.balance(SysAccount.drawings),
        t(-5000),
        reason: "برداشت سرمایه را کم می‌کند",
      );
    });

    test('سند دستی: تراز باشد، به انبار و چک دست نزند', () {
      l.post(
        JournalDraft(
          lines: [
            JournalDraftLine(accountId: SysAccount.rent.id, debit: t(100)),
            JournalDraftLine(accountId: SysAccount.cash.id, credit: t(100)),
          ],
        ),
      );
      expect(
        () => l.post(
          JournalDraft(
            lines: [
              JournalDraftLine(accountId: SysAccount.rent.id, debit: t(100)),
              JournalDraftLine(accountId: SysAccount.cash.id, credit: t(90)),
            ],
          ),
        ),
        fails('تراز نیست'),
      );
      expect(
        () => l.post(
          JournalDraft(
            lines: [
              JournalDraftLine(
                accountId: SysAccount.inventory.id,
                debit: t(100),
              ),
              JournalDraftLine(accountId: SysAccount.cash.id, credit: t(100)),
            ],
          ),
        ),
        fails('فقط با رویداد خودش'),
      );
    });
  });

  group('برگشت، تغییرناپذیری، قفل دوره', () {
    test('برگشت خرید همه چیز را برمی‌گرداند؛ رویداد اصلی می‌ماند', () {
      final e = l.post(
        PurchaseDraft(
          lines: [il(rice, 10, t(450000))],
          payments: cash(1000000),
          partyId: supplier,
        ),
      );
      l.reverse(e.id, note: 'اشتباه ثبت شد');
      expect(l.isReversed(e.id), isTrue);
      expect(l.stock(rice).qty, Qty.zero);
      expect(l.balance(SysAccount.cash), Money.zero);
      expect(l.partyBalance(supplier), Money.zero);
      expect(l.db.select('SELECT COUNT(*) n FROM events').first['n'], 2);
      expect(() => l.reverse(e.id), fails('قبلاً'));
    });

    test('دیتابیس خودش جلوی ویرایش و حذف دفتر را می‌گیرد', () {
      final e = l.post(
        PurchaseDraft(lines: [il(rice, 1, t(100))], payments: cash(100)),
      );
      for (final sql in [
        "UPDATE events SET amount = 1 WHERE id = '${e.id}'",
        "DELETE FROM events WHERE id = '${e.id}'",
        'UPDATE journal_lines SET debit = debit + 1',
        'DELETE FROM stock_moves',
        'DELETE FROM event_lines',
        'DELETE FROM audit_log',
      ]) {
        expect(
          () => l.db.execute(sql),
          throwsA(isA<SqliteException>()),
          reason: sql,
        );
      }
    });

    test('همه یا هیچ: اگر سطر دوم خراب باشد، هیچ چیز ثبت نمی‌شود', () {
      expect(
        () => l.post(
          PurchaseDraft(
            lines: [il(rice, 1, t(100)), il('ناموجود', 1, t(100))],
            payments: cash(200),
          ),
        ),
        fails('کالا پیدا نشد'),
      );
      expect(l.db.select('SELECT COUNT(*) n FROM events').first['n'], 0);
    });

    test('پیش‌نمایش هیچ چیز ثبت نمی‌کند ولی اثرها را نشان می‌دهد', () {
      final pv = l.preview(
        PurchaseDraft(lines: [il(rice, 2, t(100))], partyId: supplier),
      );
      expect(pv.stock.single.qty, Qty.of(2));
      expect(
        pv.journal.map((j) => j.accountName),
        containsAll(['موجودی کالا', 'حساب‌های پرداختنی']),
      );
      expect(l.db.select('SELECT COUNT(*) n FROM events').first['n'], 0);
    });

    test('بستن دوره', () {
      l.lockUntil(DateTime.utc(2026, 12, 31));
      expect(() => l.post(ExpenseDraft(amount: t(1))), fails('دوره بسته'));
      l.post(ExpenseDraft(amount: t(1), occurredAt: DateTime.utc(2027, 1, 2)));
    });
  });

  group('گزارش‌ها و مغایرت‌گیری', () {
    test('تراز آزمایشی، صورتحساب ریز طرف حساب، ترازنامه', () {
      stockUp(rice, 10, 400000);
      l.post(SaleDraft(lines: [il(rice, 2, t(500000))], partyId: customer));
      now = now.add(const Duration(days: 1));
      l.post(ReceiveDraft(payments: cash(600000), partyId: customer));
      final st = l.partyStatement(customer);
      expect(st.map((e) => e.kind), [LedgerKind.sale, LedgerKind.receive]);
      expect(st.map((e) => e.balance), [t(1000000), t(400000)]);
      final tb = l.trialBalance();
      expect(tb.totalDebit, tb.totalCredit);
      final inv = tb.rows.firstWhere(
        (r) => r.accountId == SysAccount.inventory.id,
      );
      expect(inv.balance, t(3200000));
      expect(inv.level, 1);
      expect(l.balanceSheet().currentProfit, t(200000));
      expect(l.partyBalances(), {customer: t(400000)});
    });

    test(
      'مغایرت با صورتحساب مشتری: سطر جاافتاده و مبلغ اشتباه پیدا می‌شود',
      () {
        stockUp(rice, 10, 400000);
        l.post(
          SaleDraft(lines: [il(rice, 2, t(500000))], partyId: customer),
        ); // ۱۰ آذر
        now = DateTime.utc(2026, 12, 12, 9);
        l.post(ReceiveDraft(payments: cash(300000), partyId: customer));
        now = DateTime.utc(2026, 12, 20, 9);
        l.post(SaleDraft(lines: [il(rice, 1, t(500000))], partyId: customer));

        // صورتحسابی که مشتری از دفتر خودش داده (دستیار هوشمند از عکس خوانده):
        final theirs = [
          CounterpartEntry.theirs(
            date: DateTime.utc(2026, 12, 11),
            theirCredit: t(1000000),
          ), // خرید از ما، یک روز بعد ثبت کرده
          CounterpartEntry.theirs(
            date: DateTime.utc(2026, 12, 12),
            theirDebit: t(350000),
          ), // می‌گوید ۳۵۰ داده
          CounterpartEntry.theirs(
            date: DateTime.utc(2026, 12, 15),
            theirDebit: t(100000),
          ), // پرداختی که ما نداریم
        ];
        final rec = l.reconcileParty(customer, theirs);
        expect(rec.matched, hasLength(1));
        expect(rec.amountMismatch.single.$2.amount, t(-350000));
        expect(rec.onlyOurs.single.kind, LedgerKind.sale);
        expect(rec.onlyTheirs.single.amount, t(-100000));
        expect(rec.ourBalance, t(1200000));
        expect(rec.theirBalance, t(550000));
        expect(rec.agrees, isFalse);
      },
    );

    test('مغایرت بانکی: اختلاف ذخیره نمی‌شود؛ تطبیق درست ذخیره می‌شود', () {
      l.post(OpeningMoneyDraft(accountId: SysAccount.bank.id, amount: t(1000)));
      l.post(ExpenseDraft(amount: t(200), payments: [Settlement.bank(t(200))]));
      final lines = l.unreconciledLines(SysAccount.bank.id);
      expect(lines.map((x) => x.amount), [t(1000), t(-200)]);
      final bad = l.reconcile(
        bankAccountId: SysAccount.bank.id,
        statementDate: now,
        statementBalance: t(790),
        lineIds: lines.map((x) => x.journalLineId).toList(),
      );
      expect(bad.saved, isFalse);
      expect(bad.difference, t(-10)); // کارمزد بانک ثبت نشده
      l.post(
        ExpenseDraft(
          amount: t(10),
          category: ExpenseCategory.bankFees,
          payments: [Settlement.bank(t(10))],
        ),
      );
      final ok = l.reconcile(
        bankAccountId: SysAccount.bank.id,
        statementDate: now,
        statementBalance: t(790),
        lineIds: l
            .unreconciledLines(SysAccount.bank.id)
            .map((x) => x.journalLineId)
            .toList(),
      );
      expect(ok.saved, isTrue);
      expect(l.unreconciledLines(SysAccount.bank.id), isEmpty);
    });
  });

  test('روز کاری شلوغ با همه نوع رویداد: دفاتر سالم و تراز', () {
    l.setVat(enabled: true);
    l.post(
      OpeningMoneyDraft(accountId: SysAccount.cash.id, amount: t(50000000)),
    );
    final shop = l.addWarehouse('شعبه');
    final items = [
      for (var i = 0; i < 5; i++)
        l.addItem(name: 'کالا $i', unit: 'عدد', taxExempt: i == 0),
    ];
    for (var i = 0; i < 40; i++) {
      final item = items[i % 5];
      now = now.add(const Duration(hours: 1));
      l.post(
        PurchaseDraft(
          lines: [il(item, 3 + i % 4, t(1000 + 37 * i))],
          partyId: supplier,
          additions: i % 3 == 0 ? t(100) : null,
        ),
      );
      final lines = [
        il(
          item,
          1 + i % 3,
          t(2500 + 11 * i),
          discount: i.isEven ? Discount.percent(5) : null,
        ),
      ];
      final total = Money.fromRial(
        l
            .preview(
              SaleDraft(
                lines: lines,
                partyId: customer,
                allowNegativeStock: true,
              ),
            )
            .invoice!
            .total,
      );
      l.post(
        SaleDraft(
          lines: lines,
          partyId: customer,
          allowNegativeStock: true,
          payments: i.isEven ? [Settlement.cash(total)] : const [],
        ),
      );
      if (i % 7 == 0) l.post(PayDraft(partyId: supplier, payments: cash(5000)));
      if (i % 5 == 0) {
        l.post(
          ExpenseDraft(amount: t(700), category: ExpenseCategory.transport),
        );
      }
      if (i % 6 == 0) {
        l.post(
          TransferDraft(
            fromWarehouseId: mainWarehouseId,
            toWarehouseId: shop,
            lines: [StockLine(item, q(1))],
          ),
        );
      }
      if (i % 9 == 0) l.post(StockCountDraft(counts: {item: q(2)}));
    }
    expect(l.verify(), isEmpty);
    expect(l.incomeStatement().netProfit, l.profit());
  });
}

extension on Ledger {
  void openingStock(String item, num qty, int unitToman) => post(
    OpeningStockDraft(
      lines: [CostLine(itemId: item, qty: q(qty), unitCost: t(unitToman))],
    ),
  );
}
