import 'package:flutter_test/flutter_test.dart';
import 'package:zena_gostar/core/money.dart';
import 'package:zena_gostar/core/quantity.dart';
import 'package:zena_gostar/data/database.dart';
import 'package:zena_gostar/ledger/drafts.dart';
import 'package:zena_gostar/ledger/export.dart';
import 'package:zena_gostar/ledger/ledger.dart';

Money t(int toman) => Money.fromToman(toman);

void main() {
  late Ledger l;
  late String customer, rice;
  var now = DateTime.utc(2026, 12, 1, 9);

  setUp(() {
    now = DateTime.utc(2026, 12, 1, 9); // ۱۰ آذر ۱۴۰۵
    l = Ledger.open(openLedgerDbInMemory(), deviceId: 'd', clock: () => now);
    customer = l.addParty(name: 'آقای رضایی');
    rice = l.addItem(name: 'برنج', unit: 'کیسه');
    l.post(
      PurchaseDraft(
        lines: [
          InvoiceLine(itemId: rice, qty: Qty.of(20), unitPrice: t(400000)),
        ],
        payments: [Settlement.cash(t(8000000))],
      ),
    );
    l.post(
      SaleDraft(
        lines: [
          InvoiceLine(itemId: rice, qty: Qty.of(2), unitPrice: t(500000)),
        ],
        partyId: customer,
      ),
    ); // ۱۰ آذر: ۱٬۰۰۰٬۰۰۰ بدهکار
    now = DateTime.utc(2026, 12, 5, 9); // ۱۴ آذر
    l.post(
      ReceiveDraft(payments: [Settlement.cash(t(300000))], partyId: customer),
    );
    now = DateTime.utc(2026, 12, 11, 9); // ۲۰ آذر
    l.post(
      SaleDraft(
        lines: [
          InvoiceLine(itemId: rice, qty: Qty.of(1), unitPrice: t(500000)),
        ],
        partyId: customer,
      ),
    );
  });

  test('صورتحساب طرف حساب از تاریخ تا تاریخ، با مانده از قبل', () {
    final csv = partyStatementCsv(
      l,
      customer,
      from: DateTime.utc(2026, 12, 3),
      to: DateTime.utc(2026, 12, 31),
    );
    expect(csv.startsWith('﻿'), isTrue, reason: 'اکسل فارسی را درست باز کند');
    final lines = csv.trim().split('\r\n');
    expect(lines, contains(',مانده از قبل,,,,10000000,بد'));
    expect(lines.where((x) => x.startsWith('۱۴۰۵/۰۹/')).length, 2);
    expect(lines.last, endsWith(',12000000,بد'));
  });

  test('فایل صورتحساب مشتری (شمسی، رقم فارسی، ستون‌های جابه‌جا) → مغایرت → فایل خروجی', () {
    // همان چیزی که مشتری از نرم‌افزار خودش خروجی گرفته: حساب ما در دفتر او.
    const theirFile = '''
صورتحساب فروشگاه رضایی
شرح;بستانکار;بدهکار;تاریخ
خرید برنج;۱۰٬۰۰۰٬۰۰۰;;۱۴۰۵/۰۹/۱۱
پرداخت نقدی;;۳٬۵۰۰٬۰۰۰;۱۴۰۵/۰۹/۱۴
کارت به کارت;;1,000,000;1405/09/16
جمع;۱۰٬۰۰۰٬۰۰۰;۴٬۵۰۰٬۰۰۰;
''';
    final theirs = parseCounterpartCsv(theirFile);
    expect(theirs.map((e) => e.amount), [t(1000000), t(-350000), t(-100000)]);

    final r = l.reconcileParty(customer, theirs);
    expect(
      r.matched,
      hasLength(1),
      reason: 'فروش ۱۰ آذر که او ۱۱ آذر ثبت کرده',
    );
    expect(
      r.amountMismatch.single.$2.ref,
      'پرداخت نقدی',
      reason: 'ما ۳۰۰ گرفتیم، او ۳۵۰ نوشته',
    );
    expect(
      r.onlyTheirs.single.ref,
      'کارت به کارت',
      reason: 'پولی که در دفتر ما نیست',
    );
    expect(
      r.onlyOurs.single.debit,
      t(500000),
      reason: 'فروش ۲۰ آذر را او ثبت نکرده',
    );
    expect(r.difference, t(1200000 - 550000));

    final out = reconciliationCsv(l, customer, r);
    expect(out, contains('مبلغ فرق دارد'));
    expect(out, contains('فقط در صورتحساب طرف'));
    expect(out, contains('فقط در دفتر ما'));
    expect(out, contains('اختلاف (ریال),6500000'));
  });

  test('فایل اکسل ویندوز فارسی (Windows-1256) و UTF-16 درست خوانده می‌شود', () {
    // «تاریخ,بدهکار,بستانکار» به Windows-1256 — «ک» عربی (ك) مثل خروجی واقعی اکسل
    final cp1256 = [
      0xCA,
      0xC7,
      0xD1,
      0xED,
      0xCE,
      0x2C,
      0xC8,
      0xCF,
      0xE5,
      0xDF,
      0xC7,
      0xD1,
      0x2C, //
      0xC8,
      0xD3,
      0xCA,
      0xC7,
      0xE4,
      0xDF,
      0xC7,
      0xD1,
      0x0A,
      ...'1405/09/14,3000000,\n'.codeUnits,
    ];
    final rows = parseCounterpartCsv(decodeStatementBytes(cp1256));
    expect(rows.single.amount, t(-300000));

    const text = 'تاریخ\tمبلغ\n1405/09/14\t5000\n';
    final utf16 = [
      0xFF,
      0xFE,
      for (final c in text.codeUnits) ...[c & 0xFF, c >> 8],
    ];
    expect(
      parseCounterpartCsv(decodeStatementBytes(utf16)).single.amount,
      Money.fromRial(5000),
    );
  });

  test('فایل بدون ستون تاریخ/مبلغ خطای روشن می‌دهد', () {
    expect(
      () => parseCounterpartCsv('a,b\n1,2'),
      throwsA(isA<FormatException>()),
    );
  });
}
