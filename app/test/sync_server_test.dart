// تست سرتاسری با سرور واقعی (FastAPI + PostgreSQL). فقط وقتی اجرا می‌شود که
// نشانی سرور داده شده باشد:
//   flutter test test/sync_server_test.dart --dart-define=ZENA_TEST_SERVER=http://127.0.0.1:8099
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:uuid/uuid.dart';
import 'package:zena_gostar/core/money.dart';
import 'package:zena_gostar/core/quantity.dart';
import 'package:zena_gostar/data/database.dart';
import 'package:zena_gostar/ledger/chart.dart';
import 'package:zena_gostar/ledger/drafts.dart';
import 'package:zena_gostar/ledger/ledger.dart';
import 'package:zena_gostar/sync/sync_engine.dart';

const server = String.fromEnvironment('ZENA_TEST_SERVER');
Money t(int toman) => Money.fromToman(toman);

void main() {
  test(
    'دو دستگاه از راه سرور واقعی یکی می‌شوند',
    skip: server.isEmpty ? 'ZENA_TEST_SERVER داده نشده' : null,
    () async {
      HttpOverrides.global = null; // flutter_test جلوی شبکه واقعی را می‌گیرد
      final cfg = SyncConfig(
        serverUrl: server,
        businessId: const Uuid().v4(),
        key: '${const Uuid().v4()}${const Uuid().v4()}'.replaceAll('-', ''),
      );
      ({Ledger ledger, SyncEngine sync}) device() {
        final db = openLedgerDbInMemory();
        final id = const Uuid().v4();
        return (
          ledger: Ledger.open(db, deviceId: id),
          sync: SyncEngine(db, deviceId: id, deviceName: 'test')
            ..configure(cfg),
        );
      }

      final pc = device(), phone = device();
      final rice = pc.ledger.addItem(
        name: 'برنج طارم',
        unit: 'کیسه',
        salePrice: t(600000),
      );
      final supplier = pc.ledger.addParty(name: 'پخش البرز');
      pc.ledger.post(
        PurchaseDraft(
          lines: [
            InvoiceLine(itemId: rice, qty: Qty.of(10), unitPrice: t(450000)),
          ],
          payments: [
            NewCheque(
              number: '77',
              bank: 'ملت',
              dueDate: DateTime(2027, 1, 5),
              amount: t(2000000),
            ),
          ],
          partyId: supplier,
        ),
      );
      final up = await pc.sync.sync();
      expect(up.pushed, greaterThan(5));

      final down = await phone.sync.sync();
      expect(down.pulled, up.pushed);
      expect(phone.ledger.stock(rice).qty, Qty.of(10));
      expect(phone.ledger.partyBalance(supplier), t(-2500000));
      expect(phone.ledger.item(rice).name, 'برنج طارم');

      // گوشی آفلاین می‌فروشد، کامپیوتر خرج ثبت می‌کند، بعد یکی می‌شوند
      phone.ledger.post(
        SaleDraft(
          lines: [
            InvoiceLine(itemId: rice, qty: Qty.of(3), unitPrice: t(600000)),
          ],
          payments: [Settlement.cash(t(1800000))],
        ),
      );
      pc.ledger.post(
        ExpenseDraft(amount: t(100000), category: ExpenseCategory.rent),
      );
      for (var i = 0; i < 2; i++) {
        await phone.sync.sync();
        await pc.sync.sync();
      }
      for (final d in [pc, phone]) {
        expect(d.ledger.stock(rice).qty, Qty.of(7));
        expect(d.ledger.balance(SysAccount.cash), t(1700000));
        expect(d.ledger.profit(), t(1800000 - 1350000 - 100000));
        expect(d.ledger.verify(), isEmpty);
        expect(d.sync.pending, 0);
      }

      // کلید اشتباه رد می‌شود
      final thief = device();
      thief.sync.configure(
        SyncConfig(
          serverUrl: server,
          businessId: cfg.businessId,
          key: 'x' * 64,
        ),
      );
      await expectLater(thief.sync.sync(), throwsA(isA<SyncException>()));
      expect(thief.ledger.items(), isEmpty);
    },
  );
}
