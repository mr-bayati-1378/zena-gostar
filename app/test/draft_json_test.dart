import 'package:flutter_test/flutter_test.dart';
import 'package:zena_gostar/core/money.dart';
import 'package:zena_gostar/core/quantity.dart';
import 'package:zena_gostar/data/database.dart';
import 'package:zena_gostar/ledger/chart.dart';
import 'package:zena_gostar/ledger/draft_json.dart';
import 'package:zena_gostar/ledger/drafts.dart';
import 'package:zena_gostar/ledger/invoice.dart';
import 'package:zena_gostar/ledger/ledger.dart';

Money t(int toman) => Money.fromToman(toman);

void main() {
  group('محاسبه فاکتور', () {
    test('تخفیف کل دقیقاً بین سطرها پخش می‌شود (بدون گم شدن ریال)', () {
      final c = calcInvoice(
        lines: [
          for (var i = 0; i < 3; i++)
            InvoiceLine(
              itemId: 'x$i',
              qty: Qty.of(1),
              unitPrice: Money.fromRial(1000),
            ),
        ],
        taxable: [true, true, true],
        vatBp: 1000,
        invoiceDiscount: Discount.amount(Money.fromRial(100)),
      );
      expect(
        c.lines.map((l) => l.invoiceDiscount).reduce((a, b) => a + b),
        100,
      );
      expect(c.net, 2900);
      expect(c.total, c.net + c.tax);
    });

    test('allocate: جمع سهم‌ها همیشه برابر کل است', () {
      for (final total in [0, 1, 7, 100, 99999]) {
        final s = allocate(total, [3, 3, 3, 1]);
        expect(s.reduce((a, b) => a + b), total);
      }
    });
  });

  group('JSON پیش‌نویس (زبان دستیار هوشمند)', () {
    test('همه نوع پیش‌نویس: رفت و برگشت بدون تغییر', () {
      final due = DateTime.utc(2027, 1, 1);
      final drafts = <EventDraft>[
        SaleDraft(
          lines: [
            InvoiceLine(
              itemId: 'i1',
              qty: Qty.milli(2500),
              unitPrice: t(100),
              discount: Discount.percent(5),
            ),
          ],
          payments: [
            Settlement.cash(t(100)),
            NewCheque(number: '۱', bank: 'ملی', dueDate: due, amount: t(50)),
          ],
          partyId: 'p1',
          invoiceDiscount: Discount.amount(t(10)),
          additions: t(5),
          allowNegativeStock: true,
          note: 'تست',
          source: DraftSource.ai,
        ),
        PurchaseDraft(
          lines: [InvoiceLine(itemId: 'i1', qty: Qty.of(1), unitPrice: t(1))],
          partyId: 'p',
        ),
        SaleReturnDraft(
          lines: [InvoiceLine(itemId: 'i1', qty: Qty.of(1), unitPrice: t(1))],
          originalId: 'e1',
        ),
        PurchaseReturnDraft(
          lines: [InvoiceLine(itemId: 'i1', qty: Qty.of(1), unitPrice: t(1))],
          partyId: 'p',
        ),
        ServiceDraft(amount: t(10), partyId: 'p'),
        ReceiveDraft(payments: [Settlement.bank(t(10))], partyId: 'p'),
        PayDraft(
          payments: [EndorseCheque(chequeId: 'c', amount: t(3))],
          partyId: 'p',
        ),
        ExpenseDraft(amount: t(7), category: ExpenseCategory.rent),
        TransferDraft(
          fromWarehouseId: 'a',
          toWarehouseId: 'b',
          lines: [StockLine('i', Qty.of(2))],
        ),
        ConsumeDraft(lines: [StockLine('i', Qty.of(1))]),
        ProduceDraft(
          inputs: [StockLine('i', Qty.of(1))],
          outputItemId: 'o',
          outputQty: Qty.of(5),
        ),
        StockCountDraft(counts: {'i': Qty.milli(1500)}),
        OpeningStockDraft(
          lines: [CostLine(itemId: 'i', qty: Qty.of(1), unitCost: t(9))],
        ),
        OpeningMoneyDraft(accountId: 'sys:cash', amount: t(9)),
        OpeningPartyDraft(partyId: 'p', balance: t(-9)),
        OwnerDraft(amount: t(9), withdraw: true),
        const ChequeActionDraft(
          chequeId: 'c',
          action: ChequeAction.deposit,
          accountId: 'sys:bank',
        ),
        JournalDraft(
          lines: [
            JournalDraftLine(accountId: 'a', debit: t(1), memo: 'م'),
            JournalDraftLine(accountId: 'b', credit: t(1)),
          ],
        ),
      ];
      expect(
        drafts.map((d) => d.kind).toSet().length,
        greaterThanOrEqualTo(LedgerKind.values.length - 4),
      );
      for (final d in drafts) {
        final j = draftToJson(d);
        expect(draftToJson(draftFromJson(j)), j, reason: d.kind.name);
      }
    });

    test('JSON نامعتبر خطای فارسی روشن می‌دهد', () {
      expect(
        () => draftFromJson({'kind': 'جادو'}),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => draftFromJson({'kind': 'sale', 'lines': []}),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'm',
            contains('lines'),
          ),
        ),
      );
      expect(
        () => draftFromJson({
          'kind': 'sale',
          'lines': [
            {'item': 'x', 'qty': '1.23456', 'price_rial': 1},
          ],
        }),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'm',
            contains('سه رقم'),
          ),
        ),
      );
    });

    test(
      'مسیر کامل دستیار: JSON → پیش‌نویس ذخیره → پیش‌نمایش → تأیید → ثبت',
      () {
        final l = Ledger.open(openLedgerDbInMemory(), deviceId: 'd');
        final rice = l.addItem(name: 'برنج', unit: 'کیسه');
        final ali = l.addParty(name: 'علی');

        // «۱۰ کیسه برنج از علی خریدم کیسه‌ای ۲۰۰ تومن، نصفش رو نقد دادم»
        final fromAi = draftFromJson({
          'kind': 'purchase',
          'source': 'ai',
          'party': ali,
          'lines': [
            {'item': rice, 'qty': '10', 'price_rial': 2000},
          ],
          'payments': [
            {'type': 'cash', 'amount_rial': 10000},
          ],
        });
        final id = l.saveDraft(fromAi, title: 'خرید برنج از علی');
        expect(l.drafts().single.source, DraftSource.ai);
        expect(l.stock(rice).qty, Qty.zero, reason: 'پیش‌نویس هیچ اثری ندارد');

        final pv = l.preview(l.loadDraft(id));
        expect(pv.amount, Money.fromRial(20000));
        expect(pv.stock.single.qty, Qty.of(10));

        final e = l.postSavedDraft(id);
        expect(l.stock(rice).qty, Qty.of(10));
        expect(l.partyBalance(ali), Money.fromRial(-10000));
        expect(l.drafts(status: 'posted').single.eventId, e.id);
        expect(
          () => l.postSavedDraft(id),
          throwsA(isA<LedgerException>()),
          reason: 'دوبار ثبت نمی‌شود',
        );
        expect(l.db.select("SELECT source FROM events").single['source'], 'ai');
        expect(l.verify(), isEmpty);
      },
    );
  });
}
