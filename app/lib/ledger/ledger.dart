/// موتور حسابداری قطعی.
///
/// ورودی: پیش‌نویس رویداد به زبان روزمره (drafts.dart).
/// خروجی، در یک تراکنش (همه یا هیچ):
///   ۱. ردیف رویداد و سطرهای فاکتور (تغییرناپذیر)
///   ۲. سند دوطرفه — جمع بدهکار همیشه برابر بستانکار
///   ۳. حرکت انبار با بهای میانگین موزون، جدا برای هر انبار
///   ۴. چک‌های تازه و تغییر وضعیت چک‌ها
///   ۵. سطر لاگ حسابرسی
/// هیچ عددی این‌جا «حدس» زده نمی‌شود؛ هوش مصنوعی فقط پیش‌نویس می‌سازد.
///
/// ساختار فایل‌ها:
///   ledger.dart          هسته: اطلاعات پایه، ثبت، پیش‌نمایش، برگشت، نوشتن
///   ledger_post.dart     تبدیل هر نوع پیش‌نویس به سند و حرکت انبار
///   ledger_drafts.dart   پیش‌نویس و پیش‌فاکتور ذخیره‌شده
///   ledger_reports.dart  تراز، دفتر، کاردکس، سود و زیان، ترازنامه، مالیات،
///                        چک‌ها، مغایرت بانکی، بررسی سلامت
library;

import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:uuid/uuid.dart';

import '../core/digits.dart';
import '../core/money.dart';
import '../core/quantity.dart';
import 'chart.dart';
import 'draft_json.dart';
import 'drafts.dart';
import 'invoice.dart';

part 'ledger_drafts.dart';
part 'ledger_post.dart';
part 'ledger_reports.dart';

/// خطایی که باید به کاربر نشان داده شود (فارسی و قابل فهم).
class LedgerException implements Exception {
  const LedgerException(this.message);
  final String message;
  @override
  String toString() => message;
}

enum ItemKind {
  goods('کالا'),
  service('خدمت');

  const ItemKind(this.label);
  final String label;
}

class PostedEvent {
  const PostedEvent(this.id, this.seq, this.warnings);
  final String id;

  /// شماره فاکتور/سند در نوع خودش.
  final int? seq;

  /// هشدارهایی که مانع ثبت نشدند (موجودی منفی، عبور از سقف اعتبار، ...).
  final List<String> warnings;
}

/// آنچه کاربر قبل از «تأیید» می‌بیند.
class Preview {
  const Preview({
    required this.kind,
    required this.amount,
    required this.journal,
    required this.stock,
    required this.warnings,
    this.invoice,
  });
  final LedgerKind kind;
  final Money amount;

  /// سند دوطرفه به زبان حسابدار (فقط حالت حسابدار نشانش می‌دهد).
  final List<PreviewJournalLine> journal;

  /// اثر روی انبار به زبان ساده: «۱۰ کارتن برنج وارد انبار اصلی می‌شود».
  final List<PreviewStockLine> stock;
  final List<String> warnings;

  /// جزئیات فاکتور (جمع، تخفیف، مالیات) برای فاکتورها.
  final InvoiceCalc? invoice;
}

class PreviewJournalLine {
  const PreviewJournalLine(
    this.accountName,
    this.partyName,
    this.debit,
    this.credit,
  );
  final String accountName;
  final String? partyName;
  final Money debit;
  final Money credit;
}

class PreviewStockLine {
  const PreviewStockLine(
    this.itemName,
    this.unit,
    this.warehouseName,
    this.qty,
    this.value,
  );
  final String itemName, unit;
  final String warehouseName;

  /// مثبت = ورود، منفی = خروج.
  final Qty qty;
  final Money value;
}

class StockLevel {
  const StockLevel(this.qty, this.value);
  final Qty qty;

  /// ارزش موجودی به بهای تمام‌شده.
  final Money value;

  /// بهای میانگین هر واحد؛ وقتی موجودی صفر یا منفی است معنی ندارد.
  Money? get averageCost => qty.isPositive
      ? Money.fromRial(
          (value.rial / qty.value).toDecimal(scaleOnInfinitePrecision: 2),
        )
      : null;
}

class MoneyAccount {
  const MoneyAccount(this.id, this.name, this.isBank);
  final String id;
  final String name;
  final bool isBank;
}

class Ledger {
  Ledger._(this.db, this.deviceId, this._clock);

  final Database db;
  final String deviceId;
  final DateTime Function() _clock;

  static Ledger open(
    Database db, {
    required String deviceId,
    DateTime Function()? clock,
  }) {
    final l = Ledger._(db, deviceId, clock ?? DateTime.now);
    l._seed();
    return l;
  }

  void _seed() {
    final now = _ts(_clock());
    final stmt = db.prepare(
      'INSERT OR IGNORE INTO accounts (id, code, name, type, parent_id, money_kind, system_key, '
      'created_at, device_id) VALUES (?,?,?,?,?,?,?,?,?)',
    );
    for (final a in SysAccount.values) {
      final money = a == SysAccount.cash
          ? 'cash'
          : (a == SysAccount.bank ? 'bank' : null);
      stmt.execute([
        a.id,
        a.code,
        a.title,
        a.type.name,
        a.parent?.id,
        money,
        a.name,
        now,
        'system',
      ]);
    }
    stmt.close();
    db.execute(
      'INSERT OR IGNORE INTO warehouses (id, name, created_at, device_id) VALUES (?,?,?,?)',
      [mainWarehouseId, 'انبار اصلی', now, 'system'],
    );
  }

  // ───────────── تنظیمات ─────────────

  String? _setting(String key) {
    final r = db.select('SELECT value FROM settings WHERE key = ?', [key]);
    return r.isEmpty ? null : r.first['value'] as String;
  }

  void _setSetting(String key, String? value) {
    if (value == null) {
      db.execute('DELETE FROM settings WHERE key = ?', [key]);
    } else {
      db.execute(
        'INSERT INTO settings (key, value) VALUES (?, ?) '
        'ON CONFLICT(key) DO UPDATE SET value = excluded.value',
        [key, value],
      );
    }
    _audit('setting', 'settings', key, {'value': value});
  }

  /// فاکتورها مالیات بر ارزش افزوده دارند؟
  bool get vatEnabled => _setting('vat_enabled') == '1';

  /// نرخ مالیات به ده‌هزارم (۱۰٪ = 1000).
  int get vatRateBp => int.parse(_setting('vat_rate_bp') ?? '1000');

  void setVat({bool? enabled, int? rateBp}) {
    if (rateBp != null && (rateBp < 0 || rateBp > 10000)) {
      throw const LedgerException('نرخ مالیات باید بین ۰ تا ۱۰۰ درصد باشد.');
    }
    if (enabled != null) _setSetting('vat_enabled', enabled ? '1' : '0');
    if (rateBp != null) _setSetting('vat_rate_bp', '$rateBp');
  }

  /// بستن دوره: هیچ رویدادی با تاریخ تا این روز ثبت نمی‌شود.
  /// پروفایل کسب‌وکار (JSON)؛ در دفتر نگه داشته می‌شود تا با همگام‌سازی به
  /// دستگاه‌های دیگر برسد.
  String? get profileJson => _setting('profile');
  set profileJson(String? json) {
    if (json != _setting('profile')) _setSetting('profile', json);
  }

  /// حالت حسابدار: تراز آزمایشی، ترازنامه و سندها دیده می‌شوند.
  bool get accountantMode => _setting('accountant_mode') == '1';
  set accountantMode(bool on) => _setSetting('accountant_mode', on ? '1' : '0');

  DateTime? get lockedUntil {
    final v = _setting('locked_until');
    return v == null ? null : DateTime.parse(v);
  }

  void lockUntil(DateTime? date) =>
      _setSetting('locked_until', date == null ? null : _ts(date));

  // ───────────── اطلاعات پایه ─────────────

  String addItem({
    required String name,
    required String unit,
    ItemKind kind = ItemKind.goods,
    Money? salePrice,
    Money? purchasePrice,
    String? barcode,
    String? code,
    String? groupId,
    bool taxExempt = false,
    Qty? minStock,
  }) {
    if (name.trim().isEmpty) throw const LedgerException('اسم کالا خالی است.');
    if (unit.trim().isEmpty) throw const LedgerException('واحد کالا خالی است.');
    final id = _uuid();
    _unique(
      () => db.execute(
        'INSERT INTO items (id, name, kind, unit, group_id, code, barcode, sale_price, purchase_price, '
        'tax_exempt, min_stock, created_at, device_id) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?)',
        [
          id,
          name.trim(),
          kind.name,
          unit.trim(),
          groupId,
          _blank(code),
          _blank(barcode), //
          salePrice?.rialInt,
          purchasePrice?.rialInt,
          taxExempt ? 1 : 0,
          minStock?.milli,
          _ts(_clock()), deviceId,
        ],
      ),
    );
    _audit('create', 'item', id, {'name': name.trim()});
    return id;
  }

  /// فقط فیلدهای داده‌شده عوض می‌شوند. سابقه هر تغییر در لاگ می‌ماند.
  void updateItem(
    String id, {
    String? name,
    String? unit,
    Money? salePrice,
    Money? purchasePrice,
    String? barcode,
    String? code,
    String? groupId,
    bool? taxExempt,
    Qty? minStock,
    bool? archived,
  }) {
    _item(id);
    final set = <String, Object?>{
      if (name != null) 'name': _nonEmpty(name, 'اسم کالا خالی است.'),
      if (unit != null) 'unit': _nonEmpty(unit, 'واحد کالا خالی است.'),
      if (salePrice != null) 'sale_price': salePrice.rialInt,
      if (purchasePrice != null) 'purchase_price': purchasePrice.rialInt,
      if (barcode != null) 'barcode': _blank(barcode),
      if (code != null) 'code': _blank(code),
      'group_id': ?groupId,
      if (taxExempt != null) 'tax_exempt': taxExempt ? 1 : 0,
      if (minStock != null) 'min_stock': minStock.milli,
      if (archived != null) 'archived': archived ? 1 : 0,
    };
    _update('items', id, set, 'item');
  }

  /// واحد فرعی: addItemUnit(نوشابه, 'باکس', Qty.of(24)) یعنی هر باکس ۲۴ عدد.
  String addItemUnit(String itemId, String name, Qty factor) {
    _item(itemId);
    if (!factor.isPositive) {
      throw const LedgerException('ضریب واحد باید بیشتر از صفر باشد.');
    }
    final id = _uuid();
    _unique(
      () => db.execute(
        'INSERT INTO item_units (id, item_id, name, factor_milli) VALUES (?,?,?,?)',
        [id, itemId, name.trim(), factor.milli],
      ),
    );
    _audit('create', 'item_unit', id, {
      'item': itemId,
      'name': name,
      'factor': factor.milli,
    });
    return id;
  }

  /// تبدیل مقدار در واحد فرعی به واحد اصلی (۲ باکس → ۴۸ عدد).
  Qty toBaseQty(String itemId, String unitName, Qty qty) {
    final item = _item(itemId);
    if (item['unit'] == unitName) return qty;
    final r = db.select(
      'SELECT factor_milli FROM item_units WHERE item_id = ? AND name = ?',
      [itemId, unitName],
    );
    if (r.isEmpty) {
      throw LedgerException('واحد «$unitName» برای این کالا تعریف نشده.');
    }
    return Qty.milli(
      roundHalfUp(
        BigInt.from(qty.milli) * BigInt.from(r.first['factor_milli'] as int),
        BigInt.from(1000),
      ),
    );
  }

  String addItemGroup(String name) {
    final id = _uuid();
    _unique(
      () => db.execute(
        'INSERT INTO item_groups (id, name, created_at, device_id) VALUES (?,?,?,?)',
        [id, _nonEmpty(name, 'اسم گروه خالی است.'), _ts(_clock()), deviceId],
      ),
    );
    _audit('create', 'item_group', id, {'name': name});
    return id;
  }

  String addParty({
    required String name,
    String? phone,
    String? nationalId,
    String? economicCode,
    String? address,
    Money? creditLimit,
  }) {
    final id = _uuid();
    db.execute(
      'INSERT INTO parties (id, name, phone, national_id, economic_code, address, credit_limit, '
      'created_at, device_id) VALUES (?,?,?,?,?,?,?,?,?)',
      [
        id,
        _nonEmpty(name, 'اسم طرف حساب خالی است.'),
        _blank(phone),
        _blank(nationalId), //
        _blank(economicCode),
        _blank(address),
        creditLimit?.rialInt,
        _ts(_clock()),
        deviceId,
      ],
    );
    _audit('create', 'party', id, {'name': name.trim()});
    return id;
  }

  void updateParty(
    String id, {
    String? name,
    String? phone,
    String? nationalId,
    String? economicCode,
    String? address,
    Money? creditLimit,
    bool? archived,
  }) {
    _requireParty(id);
    _update('parties', id, {
      if (name != null) 'name': _nonEmpty(name, 'اسم طرف حساب خالی است.'),
      if (phone != null) 'phone': _blank(phone),
      if (nationalId != null) 'national_id': _blank(nationalId),
      if (economicCode != null) 'economic_code': _blank(economicCode),
      if (address != null) 'address': _blank(address),
      if (creditLimit != null) 'credit_limit': creditLimit.rialInt,
      if (archived != null) 'archived': archived ? 1 : 0,
    }, 'party');
  }

  String addWarehouse(String name) {
    final id = _uuid();
    db.execute(
      'INSERT INTO warehouses (id, name, created_at, device_id) VALUES (?,?,?,?)',
      [id, _nonEmpty(name, 'اسم انبار خالی است.'), _ts(_clock()), deviceId],
    );
    _audit('create', 'warehouse', id, {'name': name});
    return id;
  }

  /// صندوق یا حساب بانکی تازه (مثلاً «بانک ملت ۱۲۳۴»).
  String addMoneyAccount(String name, {bool bank = false}) {
    final parent = bank ? SysAccount.bank : SysAccount.cash;
    final id = _uuid();
    db.execute(
      'INSERT INTO accounts (id, code, name, type, parent_id, money_kind, created_at, device_id) '
      'VALUES (?,?,?,?,?,?,?,?)',
      [
        id,
        _nextCode(parent.id),
        _nonEmpty(name, 'اسم حساب خالی است.'),
        parent.type.name, //
        parent.id, bank ? 'bank' : 'cash', _ts(_clock()), deviceId,
      ],
    );
    _audit('create', 'account', id, {'name': name, 'parent': parent.id});
    return id;
  }

  /// حساب معین تازه زیر یک حساب دیگر (مثلاً دسته هزینه «تبلیغات» زیر هزینه‌ها).
  String addAccount({required String name, required String parentId}) {
    final parent = _account(parentId);
    final type = AccountType.values.byName(parent['type'] as String);
    final id = _uuid();
    db.execute(
      'INSERT INTO accounts (id, code, name, type, parent_id, created_at, device_id) '
      'VALUES (?,?,?,?,?,?,?)',
      [
        id,
        _nextCode(parentId),
        _nonEmpty(name, 'اسم حساب خالی است.'),
        type.name,
        parentId, //
        _ts(_clock()), deviceId,
      ],
    );
    _audit('create', 'account', id, {'name': name, 'parent': parentId});
    return id;
  }

  String _nextCode(String parentId) {
    final p = _account(parentId)['code'] as String;
    final n =
        db.select('SELECT COUNT(*) n FROM accounts WHERE parent_id = ?', [
              parentId,
            ]).first['n']
            as int;
    var k = n + 1;
    while (db.select('SELECT 1 FROM accounts WHERE code = ?', [
      '$p${k.toString().padLeft(2, '0')}',
    ]).isNotEmpty) {
      k++;
    }
    return '$p${k.toString().padLeft(2, '0')}';
  }

  List<MoneyAccount> moneyAccounts() => [
    for (final r in db.select(
      "SELECT id, name, money_kind FROM accounts WHERE money_kind IS NOT NULL AND archived = 0 ORDER BY code",
    ))
      MoneyAccount(
        r['id'] as String,
        r['name'] as String,
        r['money_kind'] == 'bank',
      ),
  ];

  // ───────────── ثبت، پیش‌نمایش، برگشت ─────────────

  /// ثبت قطعی. یا همه‌اش انجام می‌شود یا هیچ‌چیز.
  PostedEvent post(EventDraft draft) => _tx(() => _write(_build(draft)));

  /// اثر پیش‌نویس را نشان می‌دهد بدون اینکه چیزی ثبت شود.
  /// اگر پیش‌نویس ایراد داشته باشد، همان [LedgerException] ثبت را می‌دهد.
  Preview preview(EventDraft draft) {
    final p = _build(draft);
    _checkPosting(p);
    return Preview(
      kind: draft.kind,
      amount: Money.fromRial(p.amount),
      journal: [
        for (final j in _merged(p.journal))
          PreviewJournalLine(
            _accountName(j.accountId),
            j.partyId == null ? null : _partyName(j.partyId!),
            Money.fromRial(j.debit),
            Money.fromRial(j.credit),
          ),
      ],
      stock: [
        for (final m in p.moves)
          PreviewStockLine(
            _item(m.itemId)['name'] as String,
            _item(m.itemId)['unit'] as String,
            _warehouseName(m.warehouseId),
            Qty.milli(m.qtyMilli),
            Money.fromRial(m.value),
          ),
      ],
      warnings: List.unmodifiable(p.warnings),
      invoice: p.calc,
    );
  }

  /// محاسبه فاکتور (جمع، تخفیف، مالیات، قابل پرداخت) بدون بررسی تسویه —
  /// برای نشان دادن «جمع» وقتی کاربر هنوز روش پرداخت را انتخاب نکرده.
  InvoiceCalc quote(InvoiceDraft draft) => _invoiceStart(draft).calc!;

  /// مبلغ خدمت با مالیات (اگر مالیات روشن باشد).
  Money serviceTotal(Money amount) => Money.fromRial(
    amount.rialInt +
        (vatEnabled
            ? roundHalfUp(
                BigInt.from(amount.rialInt) * BigInt.from(vatRateBp),
                BigInt.from(10000),
              )
            : 0),
  );

  /// رویداد را با یک رویداد معکوس خنثی می‌کند. خود رویداد اصلی دست نمی‌خورد.
  PostedEvent reverse(String eventId, {String? note}) =>
      _tx(() => _write(_buildReverse(eventId, note)));

  bool isReversed(String eventId) => db.select(
    'SELECT 1 FROM events WHERE reverses_id = ?',
    [eventId],
  ).isNotEmpty;

  // ───────────── نوشتن ─────────────

  void _checkPosting(_Posting p) {
    final dr = p.journal.fold(0, (s, j) => s + j.debit);
    final cr = p.journal.fold(0, (s, j) => s + j.credit);
    if (dr != cr) {
      throw StateError('سند تراز نیست ($dr ≠ $cr) — خطای برنامه، نه کاربر');
    }
    if (p.journal.isEmpty &&
        p.moves.isEmpty &&
        p.kind != LedgerKind.stockCount.name) {
      throw const LedgerException('این رویداد هیچ اثری ندارد.');
    }
    final lock = lockedUntil;
    final at = p.occurredAt ?? _clock();
    if (lock != null && p.reversesId == null && !at.isAfter(lock)) {
      throw const LedgerException(
        'این تاریخ در دوره بسته‌شده است؛ رویداد را با تاریخ بعدتر ثبت کن.',
      );
    }
  }

  PostedEvent _write(_Posting p) {
    _checkPosting(p);
    final id = _uuid();
    final now = _ts(_clock());
    final at = _ts(p.occurredAt ?? _clock());
    final seq = p.reversesId != null
        ? null
        : (db.select(
                'SELECT COALESCE(MAX(seq),0) + 1 n FROM events WHERE kind = ?',
                [p.kind],
              ).first['n']
              as int);

    for (final c in p.newCheques) {
      db.execute(
        'INSERT INTO cheques (id, direction, number, bank, due_date, amount, party_id, status, '
        'bank_account_id, created_at, device_id) VALUES (?,?,?,?,?,?,?,?,?,?,?)',
        [
          c.id,
          c.direction,
          c.number,
          c.bank,
          _ts(c.dueDate),
          c.amount,
          c.partyId,
          c.status, //
          c.bankAccountId, now, deviceId,
        ],
      );
    }

    final meta = p.chequeChanges.isEmpty
        ? null
        : jsonEncode({
            'cheques': {
              for (final e in p.chequeChanges.entries)
                e.key: {
                  'from': e.value.from,
                  'to': e.value.to,
                  'holderFrom': e.value.holderFrom,
                  'holderTo': e.value.holderTo,
                },
            },
          });

    db.execute(
      'INSERT INTO events (id, kind, seq, occurred_at, party_id, warehouse_id, amount, paid, gross, '
      'discount, tax, additions, cheque_id, ref_event_id, reverses_id, source, meta, note, created_at, '
      'device_id) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
      [
        id,
        p.kind,
        seq,
        at,
        p.partyId,
        p.warehouseId,
        p.amount,
        p.paid,
        p.gross,
        p.discount, //
        p.tax,
        p.additions,
        p.chequeId,
        p.refEventId,
        p.reversesId,
        p.source,
        meta,
        p.note,
        now,
        deviceId,
      ],
    );

    final line = db.prepare(
      'INSERT INTO event_lines (id, event_id, line_no, item_id, qty_milli, unit_price, '
      'discount, tax, net, expires_on) VALUES (?,?,?,?,?,?,?,?,?,?)',
    );
    for (var i = 0; i < p.lines.length; i++) {
      final l = p.lines[i];
      line.execute([
        _uuid(),
        id,
        i + 1,
        l.itemId,
        l.qtyMilli,
        l.unitPrice,
        l.discount,
        l.tax,
        l.net, //
        l.expiresOn == null ? null : _ts(l.expiresOn!),
      ]);
    }
    line.close();

    final jl = db.prepare(
      'INSERT INTO journal_lines (id, event_id, account_id, party_id, cheque_id, debit, '
      'credit, memo) VALUES (?,?,?,?,?,?,?,?)',
    );
    for (final j in _merged(p.journal)) {
      jl.execute([
        _uuid(),
        id,
        j.accountId,
        j.partyId,
        j.chequeId,
        j.debit,
        j.credit,
        j.memo,
      ]);
    }
    jl.close();

    final mv = db.prepare(
      'INSERT INTO stock_moves (id, event_id, item_id, warehouse_id, qty_milli, value, '
      'occurred_at) VALUES (?,?,?,?,?,?,?)',
    );
    final bal = db.prepare(
      'INSERT INTO stock_balances (item_id, warehouse_id, qty_milli, value) VALUES (?,?,?,?) '
      'ON CONFLICT(item_id, warehouse_id) DO UPDATE SET qty_milli = qty_milli + excluded.qty_milli, '
      'value = value + excluded.value',
    );
    for (final m in p.moves) {
      mv.execute([
        _uuid(),
        id,
        m.itemId,
        m.warehouseId,
        m.qtyMilli,
        m.value,
        at,
      ]);
      bal.execute([m.itemId, m.warehouseId, m.qtyMilli, m.value]);
    }
    mv.close();
    bal.close();

    for (final e in p.chequeChanges.entries) {
      final c = e.value;
      db.execute(
        'UPDATE cheques SET status = ?, holder_id = ?, bank_account_id = COALESCE(?, bank_account_id) WHERE id = ?',
        [c.to, c.holderTo, c.bankAccountId, e.key],
      );
    }

    _audit(p.reversesId == null ? 'post' : 'reverse', 'event', id, {
      'kind': p.kind,
      'amount': p.amount,
      'reverses': p.reversesId,
      'source': p.source,
    });
    return PostedEvent(id, seq, List.unmodifiable(p.warnings));
  }

  /// سطرهای هم‌حساب (حساب + طرف + چک) یکی می‌شوند تا سند تمیز بماند.
  List<_JLine> _merged(List<_JLine> lines) {
    final net = <String, (_JLine, int)>{};
    for (final j in lines) {
      final k = '${j.accountId}|${j.partyId}|${j.chequeId}';
      final cur = net[k];
      net[k] = (cur?.$1 ?? j, (cur?.$2 ?? 0) + j.debit - j.credit);
    }
    return [
      for (final (j, n) in net.values)
        if (n != 0)
          _JLine(
            j.accountId,
            j.partyId,
            debit: n > 0 ? n : 0,
            credit: n < 0 ? -n : 0,
            cheque: j.chequeId,
            memo: j.memo,
          ),
    ];
  }

  T _tx<T>(T Function() body) {
    db.execute('BEGIN IMMEDIATE');
    try {
      final r = body();
      db.execute('COMMIT');
      return r;
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  void _audit(
    String action,
    String entity,
    String entityId,
    Map<String, Object?> detail,
  ) => db.execute(
    'INSERT INTO audit_log (id, at, device_id, action, entity, entity_id, detail) VALUES (?,?,?,?,?,?,?)',
    [
      _uuid(),
      _ts(_clock()),
      deviceId,
      action,
      entity,
      entityId,
      jsonEncode(detail),
    ],
  );

  void _update(
    String table,
    String id,
    Map<String, Object?> set,
    String entity,
  ) {
    if (set.isEmpty) return;
    final cols = set.keys.map((k) => '$k = ?').join(', ');
    _unique(
      () => db.execute('UPDATE $table SET $cols WHERE id = ?', [
        ...set.values,
        id,
      ]),
    );
    _audit('update', entity, id, set);
  }

  void _unique(void Function() body) {
    try {
      body();
    } on SqliteException catch (e) {
      if (e.extendedResultCode == 2067) {
        final m = e.message;
        if (m.contains('barcode')) {
          throw const LedgerException(
            'این بارکد قبلاً برای کالای دیگری ثبت شده.',
          );
        }
        if (m.contains('code')) {
          throw const LedgerException('این کد قبلاً استفاده شده.');
        }
        throw const LedgerException('این اسم قبلاً ثبت شده.');
      }
      rethrow;
    }
  }

  // ───────────── خواندن کمکی ─────────────

  Row _item(String id) {
    final r = db.select('SELECT * FROM items WHERE id = ?', [id]);
    if (r.isEmpty) throw const LedgerException('کالا پیدا نشد.');
    return r.first;
  }

  Row _account(String id) {
    final r = db.select('SELECT * FROM accounts WHERE id = ?', [id]);
    if (r.isEmpty) throw const LedgerException('حساب پیدا نشد.');
    return r.first;
  }

  String _accountName(String id) => _account(id)['name'] as String;

  void _requireParty(String id) {
    if (db.select('SELECT 1 FROM parties WHERE id = ?', [id]).isEmpty) {
      throw const LedgerException('طرف حساب پیدا نشد.');
    }
  }

  String _partyName(String id) {
    final r = db.select('SELECT name FROM parties WHERE id = ?', [id]);
    if (r.isEmpty) throw const LedgerException('طرف حساب پیدا نشد.');
    return r.first['name'] as String;
  }

  String _warehouseName(String id) {
    final r = db.select('SELECT name FROM warehouses WHERE id = ?', [id]);
    if (r.isEmpty) throw const LedgerException('انبار پیدا نشد.');
    return r.first['name'] as String;
  }

  static String _nonEmpty(String s, String error) {
    if (s.trim().isEmpty) throw LedgerException(error);
    return s.trim();
  }

  static String? _blank(String? s) =>
      (s == null || s.trim().isEmpty) ? null : s.trim();
  static String _uuid() => const Uuid().v4();
  static String _ts(DateTime d) => d.toUtc().toIso8601String();
}

// ───────────── ساختار داخلی یک ثبت ─────────────

class _Posting {
  _Posting(this.kind, [EventDraft? d])
    : note = d?.note,
      occurredAt = d?.occurredAt,
      source = d?.source.name ?? 'user';

  final String kind;
  int amount = 0, paid = 0, gross = 0, discount = 0, tax = 0, additions = 0;
  String? partyId, warehouseId, chequeId, refEventId, reversesId, note;
  DateTime? occurredAt;
  final String source;
  InvoiceCalc? calc;
  final lines = <_ELine>[];
  final journal = <_JLine>[];
  final moves = <_Move>[];
  final warnings = <String>[];
  final newCheques = <_NewCheque>[];
  final chequeChanges = <String, _ChequeChange>{};

  /// موجودی در حال محاسبه این ثبت (کلید: کالا|انبار).
  final running = <String, (int, int)>{};

  /// مبلغ مثبت → بدهکار؛ منفی → بستانکار؛ صفر → هیچ.
  void dr(
    String account,
    int v, {
    String? party,
    String? cheque,
    String? memo,
  }) {
    if (v > 0) {
      journal.add(
        _JLine(account, party, debit: v, credit: 0, cheque: cheque, memo: memo),
      );
    }
    if (v < 0) {
      journal.add(
        _JLine(
          account,
          party,
          debit: 0,
          credit: -v,
          cheque: cheque,
          memo: memo,
        ),
      );
    }
  }

  void cr(
    String account,
    int v, {
    String? party,
    String? cheque,
    String? memo,
  }) => dr(account, -v, party: party, cheque: cheque, memo: memo);

  void drS(SysAccount a, int v, {String? party, String? cheque}) =>
      dr(a.id, v, party: party, cheque: cheque);
  void crS(SysAccount a, int v, {String? party, String? cheque}) =>
      cr(a.id, v, party: party, cheque: cheque);
}

class _ELine {
  _ELine(
    this.itemId,
    this.qtyMilli,
    this.unitPrice, {
    this.discount = 0,
    this.tax = 0,
    int? net,
    this.expiresOn,
  }) : net = net ?? 0;
  final String itemId;
  final int qtyMilli, unitPrice, discount, tax, net;
  final DateTime? expiresOn;
}

class _JLine {
  _JLine(
    this.accountId,
    this.partyId, {
    required this.debit,
    required this.credit,
    String? cheque,
    this.memo,
  }) : chequeId = cheque,
       assert((debit == 0) != (credit == 0));
  final String accountId;
  final String? partyId;
  final String? chequeId;
  final int debit, credit;
  final String? memo;
}

class _Move {
  _Move(this.itemId, this.warehouseId, this.qtyMilli, this.value);
  final String itemId, warehouseId;
  final int qtyMilli, value;
}

class _NewCheque {
  _NewCheque(
    this.id,
    this.direction,
    this.number,
    this.bank,
    this.dueDate,
    this.amount,
    this.partyId,
    this.status,
    this.bankAccountId,
  );
  final String id, direction, number, bank, partyId, status;
  final DateTime dueDate;
  final int amount;
  final String? bankAccountId;
}

class _ChequeChange {
  _ChequeChange(
    this.from,
    this.to, {
    this.holderFrom,
    this.holderTo,
    this.bankAccountId,
  });
  final String? from;
  final String to;
  final String? holderFrom, holderTo, bankAccountId;
}
