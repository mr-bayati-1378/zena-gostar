import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:zena_gostar/core/money.dart';
import 'package:zena_gostar/core/quantity.dart';
import 'package:zena_gostar/data/database.dart';
import 'package:zena_gostar/ledger/chart.dart';
import 'package:zena_gostar/ledger/drafts.dart';
import 'package:zena_gostar/ledger/ledger.dart';
import 'package:zena_gostar/sync/sync_engine.dart';

Money t(int toman) => Money.fromToman(toman);

/// سرور در حافظه، با همان قاعده‌های سرور واقعی.
class FakeServer {
  final changes = <SyncChange>[];
  final batches = <String>{};
  final ledgerRows = <String>{};
  bool down = false;
  int pageSize = 1000;
}

class FakeTransport implements SyncTransport {
  FakeTransport(this.s);
  final FakeServer s;

  void _check() {
    if (s.down) throw const SyncException('به سرور وصل نشد.');
  }

  @override
  Future<void> register(String deviceId, {String? name}) async => _check();

  @override
  Future<void> push(
    String deviceId,
    String batchId,
    List<SyncChange> cs,
  ) async {
    _check();
    if (!s.batches.add(batchId)) return;
    for (final c in cs) {
      if (syncLedgerTables.containsKey(c.table) &&
          !s.ledgerRows.add('${c.table}/${c.id}')) {
        continue;
      }
      s.changes.add(
        SyncChange(
          seq: s.changes.length + 1,
          deviceId: deviceId,
          table: c.table,
          id: c.id,
          data: Map.of(c.data),
        ),
      );
    }
  }

  @override
  Future<PullPage> pull(int after, {int limit = 1000}) async {
    _check();
    final rest = s.changes
        .where((c) => c.seq > after)
        .take(s.pageSize)
        .toList();
    final next = rest.isEmpty ? after : rest.last.seq;
    return PullPage(rest, next, next < s.changes.length);
  }
}

class Device {
  Device(FakeServer server, String id, {bool join = true})
    : db = openLedgerDbInMemory() {
    ledger = Ledger.open(db, deviceId: id);
    sync = SyncEngine(
      db,
      deviceId: id,
      transport: (_) => FakeTransport(server),
    );
    if (join) {
      sync.configure(
        const SyncConfig(serverUrl: 'http://test', businessId: 'b1', key: 'k'),
      );
    }
  }
  final Database db;
  late final Ledger ledger;
  late final SyncEngine sync;

  /// همه ردیف‌های همگام‌شدنی، برای مقایسه دو دستگاه.
  Map<String, List<String>> dump() => {
    for (final t in [
      ...syncMasterTables.keys,
      ...syncLedgerTables.keys,
      'stock_balances',
    ])
      t: [
        for (final r in db.select(
          t == 'settings'
              ? "SELECT * FROM settings WHERE key IN ('vat_enabled','vat_rate_bp','locked_until','profile')"
              : 'SELECT * FROM $t',
        ))
          // ردیف‌های سیستمی روی هر دستگاه جدا ساخته می‌شوند (زمان ساختشان فرق دارد)
          if (!'${r.values.first}'.startsWith('sys:') &&
              r.values.first != 'wh:main')
            r.values.join('|'),
      ]..sort(),
  };
}

Future<void> settle(List<Device> ds) async {
  for (var round = 0; round < 3; round++) {
    for (final d in ds) {
      await d.sync.sync();
    }
  }
}

void main() {
  late FakeServer server;
  late Device a, b;
  setUp(() {
    server = FakeServer();
    a = Device(server, 'device-a');
    b = Device(server, 'device-b');
  });

  test(
    'هر چه روی دستگاه اول ثبت شده، با همان اعداد به دستگاه دوم می‌رسد',
    () async {
      final l = a.ledger;
      final rice = l.addItem(name: 'برنج', unit: 'کیسه', salePrice: t(600000));
      final supplier = l.addParty(name: 'پخش البرز');
      final customer = l.addParty(name: 'علی');
      l.post(
        PurchaseDraft(
          lines: [
            InvoiceLine(itemId: rice, qty: Qty.of(10), unitPrice: t(450000)),
          ],
          payments: [Settlement.cash(t(1000000))],
          partyId: supplier,
        ),
      );
      l.post(
        SaleDraft(
          lines: [
            InvoiceLine(itemId: rice, qty: Qty.of(3), unitPrice: t(600000)),
          ],
          payments: [
            NewCheque(
              number: '1',
              bank: 'ملت',
              dueDate: DateTime(2027, 1, 5),
              amount: t(1000000),
            ),
          ],
          partyId: customer,
        ),
      );
      l.setVat(enabled: true);
      expect(a.sync.pending, greaterThan(0));

      final r1 = await a.sync.sync();
      expect(r1.pushed, greaterThan(10));
      expect(a.sync.pending, 0);
      final r2 = await b.sync.sync();
      expect(r2.pulled, r1.pushed);
      expect(
        b.sync.pending,
        0,
        reason: 'تغییر دریافتی نباید دوباره در صف فرستادن برود',
      );

      final lb = b.ledger;
      expect(lb.stock(rice).qty, Qty.of(7));
      expect(lb.stock(rice).value, l.stock(rice).value);
      expect(lb.partyBalance(supplier), t(-3500000));
      expect(lb.partyBalance(customer), t(800000));
      expect(lb.cheques().single.status, 'inHand');
      expect(lb.vatEnabled, isTrue);
      expect(lb.profit(), l.profit());
      expect(lb.verify(), isEmpty);
      expect(b.dump(), a.dump());

      // دوباره همگام کردن چیزی را عوض نمی‌کند
      final r3 = await b.sync.sync();
      expect((r3.pushed, r3.pulled), (0, 0));
    },
  );

  test('دو دستگاه آفلاین کار می‌کنند و بعد یکی می‌شوند', () async {
    final rice = a.ledger.addItem(name: 'برنج', unit: 'کیسه');
    a.ledger.post(
      OpeningStockDraft(
        lines: [CostLine(itemId: rice, qty: Qty.of(20), unitCost: t(400000))],
      ),
    );
    await settle([a, b]);

    // هر دو بدون اینترنت
    a.ledger.post(
      SaleDraft(
        lines: [
          InvoiceLine(itemId: rice, qty: Qty.of(5), unitPrice: t(600000)),
        ],
        payments: [Settlement.cash(t(3000000))],
      ),
    );
    final ali = b.ledger.addParty(name: 'علی');
    b.ledger.post(
      SaleDraft(
        lines: [
          InvoiceLine(itemId: rice, qty: Qty.of(4), unitPrice: t(600000)),
        ],
        payments: const [],
        partyId: ali,
      ),
    );
    b.ledger.post(
      ExpenseDraft(amount: t(200000), category: ExpenseCategory.rent),
    );

    await settle([a, b]);
    for (final d in [a, b]) {
      expect(d.ledger.stock(rice).qty, Qty.of(11));
      expect(d.ledger.balance(SysAccount.cash), t(2800000));
      expect(d.ledger.partyBalance(ali), t(2400000));
      expect(d.ledger.verify(), isEmpty);
      expect(d.ledger.trialBalance().isBalanced, isTrue);
    }
    expect(b.dump(), a.dump());
  });

  test('اطلاعات پایه: آخرین تغییری که به سرور برسد برنده است', () async {
    final ali = a.ledger.addParty(name: 'علی');
    await settle([a, b]);
    a.ledger.updateParty(ali, name: 'علی احمدی');
    b.ledger.updateParty(ali, phone: '0912');
    await a.sync.sync();
    await b.sync.sync(); // b دیرتر رسید
    await settle([a, b]);
    expect(a.ledger.party(ali).name, b.ledger.party(ali).name);
    expect(a.ledger.party(ali).phone, '0912');
    expect(b.dump(), a.dump());
  });

  test(
    'دو دستگاه جدا از هم حساب بانکی می‌سازند: کد تکراری حل می‌شود',
    () async {
      final x = a.ledger.addMoneyAccount('ملت', bank: true);
      final y = b.ledger.addMoneyAccount('صادرات', bank: true);
      await settle([a, b]);
      for (final d in [a, b]) {
        final names = d.ledger.moneyAccounts().map((m) => m.name);
        expect(names, containsAll(['ملت', 'صادرات']));
      }
      expect(b.dump(), a.dump());
      // هر دو حساب قابل استفاده‌اند
      a.ledger.post(OpeningMoneyDraft(amount: t(1000), accountId: x));
      a.ledger.post(OpeningMoneyDraft(amount: t(2000), accountId: y));
      await settle([a, b]);
      expect(b.ledger.balanceOf(y), t(2000));
      expect(b.ledger.verify(), isEmpty);
    },
  );

  test('اینترنت قطع است: صف می‌ماند و بعد می‌رود', () async {
    a.ledger.addParty(name: 'علی');
    server.down = true;
    await expectLater(a.sync.sync(), throwsA(isA<SyncException>()));
    expect(a.sync.lastError, isNotNull);
    expect(a.sync.pending, greaterThan(0));
    server.down = false;
    await a.sync.sync();
    expect(a.sync.lastError, isNull);
    expect(a.sync.pending, 0);
    expect(a.sync.lastSyncAt, isNotNull);
    await b.sync.sync();
    expect(b.ledger.parties().single.name, 'علی');
  });

  test('دریافت صفحه‌صفحه و برگرداندن رویداد و چک', () async {
    server.pageSize = 7;
    final rice = a.ledger.addItem(name: 'برنج', unit: 'کیسه');
    final ali = a.ledger.addParty(name: 'علی');
    a.ledger.post(
      OpeningStockDraft(
        lines: [CostLine(itemId: rice, qty: Qty.of(20), unitCost: t(400000))],
      ),
    );
    final sale = a.ledger.post(
      SaleDraft(
        lines: [
          InvoiceLine(itemId: rice, qty: Qty.of(5), unitPrice: t(600000)),
        ],
        payments: [
          NewCheque(
            number: '9',
            bank: 'ملی',
            dueDate: DateTime(2027, 2, 1),
            amount: t(3000000),
          ),
        ],
        partyId: ali,
      ),
    );
    await settle([a, b]);
    final chequeId = b.ledger.cheques().single.id;
    b.ledger.post(
      ChequeActionDraft(chequeId: chequeId, action: ChequeAction.deposit),
    );
    await settle([a, b]);
    expect(a.ledger.cheques().single.status, 'deposited');
    b.ledger.post(
      ChequeActionDraft(chequeId: chequeId, action: ChequeAction.bounce),
    );
    await settle([a, b]);
    expect(a.ledger.partyBalance(ali), t(3000000));
    expect(a.ledger.isReversed(sale.id), isFalse);
    expect(a.ledger.verify(), isEmpty);
    expect(b.dump(), a.dump());
  });

  test('برگرداندن هم‌زمان یک رویداد روی دو دستگاه گزارش می‌شود', () async {
    final e = a.ledger.post(
      ExpenseDraft(amount: t(100000), category: ExpenseCategory.other),
    );
    await settle([a, b]);
    a.ledger.reverse(e.id);
    b.ledger.reverse(e.id);
    await settle([a, b]);
    expect(a.sync.conflicts(), isNotEmpty);
    expect(b.sync.conflicts(), isNotEmpty);
    // اعداد هر دو دستگاه یکی است و دفتر تراز می‌ماند
    expect(
      a.ledger.balance(SysAccount.cash),
      b.ledger.balance(SysAccount.cash),
    );
    expect(a.ledger.trialBalance().isBalanced, isTrue);
    expect(b.ledger.trialBalance().isBalanced, isTrue);
  });

  test(
    'دیتابیس قدیمی: هر چه قبل از روشن شدن همگام‌سازی ثبت شده هم فرستاده می‌شود',
    () async {
      final solo = Device(server, 'device-c', join: false);
      final rice = solo.ledger.addItem(name: 'برنج', unit: 'کیسه');
      solo.ledger.post(
        OpeningStockDraft(
          lines: [CostLine(itemId: rice, qty: Qty.of(2), unitCost: t(1000))],
        ),
      );
      expect((await solo.sync.sync()).pushed, 0, reason: 'خاموش است');
      solo.sync.configure(
        const SyncConfig(serverUrl: 'http://test', businessId: 'b1', key: 'k'),
      );
      await solo.sync.sync();
      await b.sync.sync();
      expect(b.ledger.stock(rice).qty, Qty.of(2));
      expect(b.ledger.verify(), isEmpty);
    },
  );
}
