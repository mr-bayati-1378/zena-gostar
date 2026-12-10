import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zena_gostar/app.dart';
import 'package:zena_gostar/app_state.dart';
import 'package:zena_gostar/assistant/assistant.dart';
import 'package:zena_gostar/core/business.dart';
import 'package:zena_gostar/core/money.dart';
import 'package:zena_gostar/core/quantity.dart';
import 'package:zena_gostar/data/database.dart';
import 'package:zena_gostar/data/profile_store.dart';
import 'package:zena_gostar/ledger/chart.dart';
import 'package:zena_gostar/ledger/drafts.dart';
import 'package:zena_gostar/ledger/ledger.dart';
import 'package:zena_gostar/sync/transport.dart';
import 'package:zena_gostar/ui/event_flow.dart';

Money t(int toman) => Money.fromToman(toman);

class FakeAssistant implements AssistantClient {
  final replies = <Map<String, Object?>>[];
  final asked = <(String, Map<String, Object?>)>[];

  @override
  Future<AssistantIntent> ask(String text, Map<String, Object?> context) async {
    asked.add((text, context));
    return AssistantIntent(replies.removeAt(0));
  }

  @override
  Future<AssistantIntent> invoicePhoto(
    List<int> bytes,
    String fileName,
    Map<String, Object?> context,
  ) async => AssistantIntent(replies.removeAt(0));

  @override
  Future<List<CounterpartEntry>> statement(
    List<int> bytes,
    String fileName,
  ) async => const [];
}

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

void main() {
  group('قصد دستیار ← پیش‌نویس فرم', () {
    late Ledger l;
    late String rice, ali;
    setUp(() {
      l = Ledger.open(openLedgerDbInMemory(), deviceId: 'd');
      rice = l.addItem(
        name: 'برنج طارم هاشمی',
        unit: 'کیلو',
        salePrice: t(125000),
      );
      l.addItem(name: 'روغن سرخ‌کردنی', unit: 'عدد');
      ali = l.addParty(name: 'علی احمدی');
      l.addParty(name: 'علی رضایی');
    });

    test(
      'اسم‌ها با داده‌های دستگاه تطبیق داده می‌شوند و مبلغ به واحد کاربر است',
      () {
        final f = prefillFromIntent(
          const AssistantIntent({
            'kind': 'sale',
            'party': 'علي احمدی', // «ي» عربی
            'lines': [
              {'item': 'برنج طارم', 'qty': 2.5, 'unit_price': 130000},
              {'item': 'روغن سرخ کردنی', 'qty': 2, 'unit_price': null},
              {'item': 'ماکارونی', 'qty': 1},
            ],
            'discount': 5000,
            'payment': 'credit',
            'note': ' عجله‌ای ',
          }),
          l,
          MoneyUnit.toman,
        );
        expect(f.partyId, ali);
        expect(f.lines, hasLength(2));
        expect(f.lines.first.itemId, rice);
        expect(f.lines.first.qty, Qty.tryParse('2.5'));
        expect(f.lines.first.unitPrice, t(130000));
        expect(
          f.lines.last.unitPrice,
          isNull,
          reason: 'قیمت نگفته؛ قیمت پیش‌فرض کالا می‌آید',
        );
        expect(f.unknownItems, ['ماکارونی']);
        expect(f.discount, t(5000));
        expect(f.pay, PrefillPay.credit);
        expect(f.note, 'عجله‌ای');
        expect(f.source, DraftSource.ai);
      },
    );

    test('اسم مبهم یا ناشناخته حدس زده نمی‌شود', () {
      final f = prefillFromIntent(
        const AssistantIntent({
          'kind': 'receive',
          'party': 'علی',
          'amount': 500000,
          'payment': 'bank',
        }),
        l,
        MoneyUnit.rial,
      );
      expect(f.partyId, isNull, reason: 'دو «علی» داریم');
      expect(f.unknownParty, 'علی');
      expect(f.amount, Money.fromRial(500000));
      expect(f.pay, PrefillPay.card);
    });

    test('خروجی عجیب مدل برنامه را نمی‌شکند', () {
      final f = prefillFromIntent(
        const AssistantIntent({
          'kind': 'expense',
          'amount': -3,
          'lines': 'x',
          'expense_category': 'spaceship',
          'payment': 7,
          'cheque': 'no',
        }),
        l,
        MoneyUnit.toman,
      );
      expect(f.amount, isNull);
      expect(f.lines, isEmpty);
      expect(f.category, isNull);
      expect(f.pay, isNull);
    });

    test('عددهای دفتر برای جواب دادن به سؤال‌ها فرستاده می‌شود', () {
      final profile = BusinessProfile(
        id: 'b',
        name: 'فروشگاه',
        kind: BusinessKind.retail,
        capabilities: const {},
        unit: MoneyUnit.toman,
        revision: 1,
        createdAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
      );
      l.post(
        OpeningStockDraft(
          lines: [CostLine(itemId: rice, qty: Qty.of(10), unitCost: t(100000))],
        ),
      );
      l.post(
        SaleDraft(
          lines: [
            InvoiceLine(itemId: rice, qty: Qty.of(2), unitPrice: t(125000)),
          ],
          payments: const [],
          partyId: ali,
        ),
      );
      final c = assistantContext(l, profile);
      expect(c['money_unit'], 'toman');
      expect((c['items'] as List).first, {
        'name': 'برنج طارم هاشمی',
        'unit': 'کیلو',
      });
      expect(c['parties'], contains('علی احمدی'));
      final facts = c['facts'] as Map;
      expect(facts['طلب از دیگران'], '۲۵۰٬۰۰۰ تومان');
      expect(facts['سود این ماه'], '۵۰٬۰۰۰ تومان');
      expect(facts['بیشترین بدهکارها'], contains('علی احمدی'));
      // هیچ شناسه‌ای به سرور نمی‌رود
      expect(jsonEncode(c), isNot(contains(ali)));
    });

    test('صورتحسابی که سرور خوانده به سطرهای مغایرت تبدیل می‌شود', () {
      final rows = counterpartFromServer({
        'money_unit': 'rial',
        'rows': [
          {
            'date': '1405/09/14',
            'debit': 0,
            'credit': 25000000,
            'description': 'فاکتور ۱۱۸',
          },
          {'date': '۱۴۰۵/۰۹/۱۹', 'debit': 10000000, 'credit': 0},
          {'date': 'نامعلوم', 'debit': 5, 'credit': 0},
        ],
      });
      expect(rows, hasLength(2));
      expect(rows[0].amount, Money.fromRial(25000000));
      expect(rows[0].ref, 'فاکتور ۱۱۸');
      expect(rows[1].amount, Money.fromRial(-10000000));
    });
  });

  test('کلاینت HTTP: نشانی، کلید و خطای فارسی سرور', () async {
    late http.Request seen;
    final client = HttpAssistantClient(
      SyncConfig(
        serverUrl: 'https://s.example/',
        businessId: 'biz',
        key: 'k' * 64,
      ),
      client: MockClient((r) async {
        seen = r;
        if (r.body.contains('خراب')) {
          return http.Response.bytes(
            utf8.encode(jsonEncode({'detail': 'دستیار جواب قابل‌فهمی نداد.'})),
            502,
          );
        }
        return http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'kind': 'answer',
              'answer': 'سود این ماه ۵۰ هزار تومان است.',
            }),
          ),
          200,
        );
      }),
    );
    final r = await client.ask('چقدر سود کردم؟', {'today': '1405/09/19'});
    expect(r.isEvent, isFalse);
    expect(r.answer, contains('سود'));
    expect(
      seen.url.toString(),
      'https://s.example/v1/businesses/biz/assistant',
    );
    expect(seen.headers['Authorization'], 'Bearer ${'k' * 64}');
    await expectLater(
      client.ask('خراب', const {}),
      throwsA(
        isA<AssistantException>().having(
          (e) => e.message,
          'message',
          contains('قابل‌فهمی'),
        ),
      ),
    );
  });

  testWidgets('جمله ← فرم پرشده ← تأیید ← ثبت با برچسب دستیار', (w) async {
    w.view.physicalSize = const Size(390, 2400) * 2;
    w.view.devicePixelRatio = 2;
    addTearDown(w.view.reset);
    final fake = FakeAssistant();
    final app = await AppController.load(MemoryProfileStore(), assistant: fake);
    await app.createBusiness(
      name: 'فروشگاه رضایی',
      kind: BusinessKind.retail,
      capabilities: kindPresets[BusinessKind.retail]!,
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

    await tapText(w, 'به دستیار بگو');
    fake.replies.add({
      'kind': 'sale',
      'party': 'علی احمدی',
      'lines': [
        {'item': 'برنج', 'qty': 2, 'unit_price': null},
        {'item': 'ماکارونی', 'qty': 1, 'unit_price': 30000},
      ],
      'payment': 'credit',
    });
    await w.enterText(
      find.byType(TextField).first,
      'دو کیسه برنج و یک ماکارونی به علی احمدی نسیه دادم',
    );
    await w.pump();
    await tapText(w, 'بفرست');

    expect(find.text('پیش‌نویس دستیار'), findsOneWidget);
    expect(find.text('کالای «ماکارونی» را پیدا نکردم'), findsOneWidget);
    expect(find.text('۲ کیسه × ۶۰۰٬۰۰۰ تومان'), findsOneWidget);
    expect(find.text('علی احمدی'), findsOneWidget);
    expect(l.events(), hasLength(1), reason: 'دستیار هیچ چیزی ثبت نکرده');

    await tapText(w, 'ادامه');
    expect(
      find.textContaining('علی احمدی ۱٬۲۰۰٬۰۰۰ تومان به تو بدهکار می‌شود'),
      findsOneWidget,
    );
    await tapText(w, 'تأیید و ثبت');
    expect(l.partyBalance(ali), t(1200000));
    expect(l.stock(rice).qty, Qty.of(8));
    expect(l.events(kinds: {LedgerKind.sale}).single.source, DraftSource.ai);
    expect(l.verify(), isEmpty);

    // سؤال: جواب نشان داده می‌شود، چیزی ثبت نمی‌شود
    await tapText(w, 'به دستیار بگو');
    fake.replies.add({
      'kind': 'answer',
      'answer': 'علی احمدی ۱٬۲۰۰٬۰۰۰ تومان بدهکار است.',
    });
    await w.enterText(find.byType(TextField).first, 'علی چقدر بدهکاره؟');
    await w.pump();
    await tapText(w, 'بفرست');
    expect(find.text('علی احمدی ۱٬۲۰۰٬۰۰۰ تومان بدهکار است.'), findsOneWidget);
    expect(
      (fake.asked.last.$2['facts'] as Map)['طلب از دیگران'],
      '۱٬۲۰۰٬۰۰۰ تومان',
    );
    expect(l.balance(SysAccount.cash), Money.zero);
  });

  testWidgets('بدون سرور: دستیار توضیح می‌دهد و بقیه برنامه کار می‌کند', (
    w,
  ) async {
    w.view.physicalSize = const Size(390, 2000) * 2;
    w.view.devicePixelRatio = 2;
    addTearDown(w.view.reset);
    final app = await AppController.load(MemoryProfileStore());
    await app.createBusiness(
      name: 'فروشگاه',
      kind: BusinessKind.retail,
      capabilities: kindPresets[BusinessKind.retail]!,
      unit: MoneyUnit.toman,
    );
    await w.pumpWidget(ZenaApp(controller: app));
    await tapText(w, 'به دستیار بگو');
    expect(find.text('اول همگام‌سازی را روشن کن'), findsOneWidget);
    expect(find.text('بفرست'), findsNothing);
  });
}
