part of 'ledger.dart';

// ───────────── مدل‌های گزارش ─────────────

class TrialRow {
  const TrialRow({
    required this.accountId,
    required this.code,
    required this.name,
    required this.type,
    required this.level,
    required this.debit,
    required this.credit,
  });
  final String accountId, code, name;
  final AccountType type;

  /// ۰ = گروه، ۱ = کل، ۲ = معین ...
  final int level;

  /// گردش بدهکار و بستانکار (با زیرحساب‌ها).
  final Money debit, credit;

  /// مانده: مثبت یعنی بدهکار.
  Money get balance => debit - credit;
}

class TrialBalance {
  const TrialBalance(this.rows);
  final List<TrialRow> rows;
  Money get totalDebit =>
      rows.where((r) => r.level == 0).fold(Money.zero, (s, r) => s + r.debit);
  Money get totalCredit =>
      rows.where((r) => r.level == 0).fold(Money.zero, (s, r) => s + r.credit);
  bool get isBalanced => totalDebit == totalCredit;
}

/// یک سطر از دفتر یک حساب، صورتحساب طرف حساب یا کاردکس.
class LedgerEntry {
  const LedgerEntry({
    required this.eventId,
    required this.date,
    required this.kind,
    required this.seq,
    required this.debit,
    required this.credit,
    required this.balance,
    this.note,
  });
  final String eventId;
  final DateTime date;
  final LedgerKind kind;
  final int? seq;
  final Money debit, credit;

  /// مانده بعد از این سطر (مثبت = بدهکار).
  final Money balance;
  final String? note;
}

class KardexEntry {
  const KardexEntry({
    required this.eventId,
    required this.date,
    required this.kind,
    required this.warehouseId,
    required this.qty,
    required this.value,
    required this.balanceQty,
    required this.balanceValue,
  });
  final String eventId;
  final DateTime date;
  final LedgerKind kind;
  final String warehouseId;
  final Qty qty;
  final Money value;
  final Qty balanceQty;
  final Money balanceValue;
}

class ItemInfo {
  const ItemInfo({
    required this.id,
    required this.name,
    required this.unit,
    required this.kind,
    this.salePrice,
    this.purchasePrice,
    this.barcode,
    this.code,
    this.minStock,
    this.taxExempt = false,
    this.archived = false,
  });
  final String id, name, unit;
  final ItemKind kind;
  final Money? salePrice, purchasePrice;
  final String? barcode, code;
  final Qty? minStock;
  final bool taxExempt, archived;
}

class WarehouseInfo {
  const WarehouseInfo(this.id, this.name);
  final String id, name;
}

class PartyInfo {
  const PartyInfo({
    required this.id,
    required this.name,
    this.phone,
    this.creditLimit,
    this.archived = false,
  });
  final String id, name;
  final String? phone;
  final Money? creditLimit;
  final bool archived;
}

/// خلاصه یک رویداد برای فهرست‌ها.
class EventInfo {
  const EventInfo({
    required this.id,
    required this.kind,
    required this.seq,
    required this.date,
    required this.amount,
    required this.paid,
    required this.gross,
    required this.discount,
    required this.tax,
    required this.additions,
    required this.isReversal,
    required this.isReversed,
    this.partyId,
    this.partyName,
    this.note,
    this.source = DraftSource.user,
  });
  final String id;
  final LedgerKind kind;
  final int? seq;
  final DateTime date;
  final Money amount, paid, gross, discount, tax, additions;

  /// خودش یک رویداد معکوس است.
  final bool isReversal;

  /// بعداً برگردانده شده.
  final bool isReversed;
  final String? partyId, partyName, note;
  final DraftSource source;
}

class EventLineInfo {
  const EventLineInfo(
    this.itemId,
    this.itemName,
    this.unit,
    this.qty,
    this.unitPrice,
    this.discount,
    this.tax,
    this.net,
  );
  final String itemId, itemName, unit;
  final Qty qty;
  final Money unitPrice, discount, tax, net;
}

class StockRow {
  const StockRow(this.itemId, this.name, this.unit, this.level, this.minStock);
  final String itemId, name, unit;
  final StockLevel level;
  final Qty? minStock;
  bool get isLow => minStock != null && level.qty.compareTo(minStock!) <= 0;
}

class IncomeStatement {
  const IncomeStatement({
    required this.sales,
    required this.salesReturns,
    required this.salesDiscounts,
    required this.serviceIncome,
    required this.otherIncome,
    required this.costOfSales,
    required this.expenses,
  });
  final Money sales,
      salesReturns,
      salesDiscounts,
      serviceIncome,
      otherIncome,
      costOfSales;

  /// هزینه‌های عملیاتی به تفکیک حساب.
  final Map<String, Money> expenses;

  Money get netSales => sales - salesReturns - salesDiscounts;
  Money get grossProfit => netSales + serviceIncome - costOfSales;
  Money get totalExpenses => expenses.values.fold(Money.zero, (s, v) => s + v);
  Money get netProfit => grossProfit + otherIncome - totalExpenses;
}

class BalanceSheet {
  const BalanceSheet({
    required this.assets,
    required this.liabilities,
    required this.equity,
    required this.currentProfit,
  });
  final Money assets, liabilities, equity, currentProfit;
  bool get isBalanced => assets == liabilities + equity + currentProfit;
}

class VatReport {
  const VatReport(this.output, this.input);

  /// مالیات گرفته‌شده از مشتری‌ها.
  final Money output;

  /// مالیات پرداخت‌شده در خریدها.
  final Money input;

  /// مثبت = باید به اداره مالیات پرداخت شود.
  Money get payable => output - input;
}

class ChequeInfo {
  const ChequeInfo({
    required this.id,
    required this.incoming,
    required this.number,
    required this.bank,
    required this.dueDate,
    required this.amount,
    required this.partyId,
    required this.status,
    this.holderId,
  });
  final String id, number, bank, partyId, status;
  final bool incoming;
  final DateTime dueDate;
  final Money amount;
  final String? holderId;
  String get statusLabel => chequeStatusLabel(status);
}

/// یک سطر از صورتحسابی که طرف حساب به ما داده (یا دستیار هوشمند از عکس/فایلش خوانده).
class CounterpartEntry {
  /// [amount] از دید ما: مثبت = طرف به ما بدهکارتر شد (به او فروختیم یا به او
  /// پول دادیم)؛ منفی = بستانکارتر شد (از او خریدیم یا به ما پول داد).
  const CounterpartEntry({required this.date, required this.amount, this.ref});

  /// سطر به زبان دفتر خود طرف: در دفتر او، حساب ما بدهکار شود یعنی او به ما
  /// پول داده یا جنس پس داده؛ بستانکار شود یعنی از ما خریده.
  factory CounterpartEntry.theirs({
    required DateTime date,
    Money? theirDebit,
    Money? theirCredit,
    String? ref,
  }) => CounterpartEntry(
    date: date,
    amount: (theirCredit ?? Money.zero) - (theirDebit ?? Money.zero),
    ref: ref,
  );

  final DateTime date;
  final Money amount;
  final String? ref;
}

/// نتیجه مغایرت‌گیری با طرف حساب.
class PartyReconciliation {
  const PartyReconciliation({
    required this.matched,
    required this.amountMismatch,
    required this.onlyOurs,
    required this.onlyTheirs,
    required this.ourBalance,
    required this.theirBalance,
  });

  /// سطرهایی که هر دو طرف یکسان ثبت کرده‌ایم.
  final List<(LedgerEntry, CounterpartEntry)> matched;

  /// هم‌تاریخ ولی با مبلغ متفاوت — احتمالاً اشتباه تایپی یا تخفیف ثبت‌نشده.
  final List<(LedgerEntry, CounterpartEntry)> amountMismatch;

  /// در دفتر ما هست، در صورتحساب او نیست.
  final List<LedgerEntry> onlyOurs;

  /// در صورتحساب او هست، در دفتر ما نیست.
  final List<CounterpartEntry> onlyTheirs;
  final Money ourBalance, theirBalance;
  Money get difference => ourBalance - theirBalance;
  bool get agrees =>
      difference.isZero &&
      amountMismatch.isEmpty &&
      onlyOurs.isEmpty &&
      onlyTheirs.isEmpty;
}

class BankLine {
  const BankLine(
    this.journalLineId,
    this.date,
    this.amount,
    this.kind,
    this.memo,
  );
  final String journalLineId;
  final DateTime date;

  /// مثبت = واریز به حساب، منفی = برداشت.
  final Money amount;
  final LedgerKind kind;
  final String? memo;
}

class ReconcileResult {
  const ReconcileResult(this.bookCleared, this.statementBalance, this.saved);

  /// مانده دفتر بر اساس سطرهای تطبیق‌خورده.
  final Money bookCleared;
  final Money statementBalance;
  final bool saved;
  Money get difference => statementBalance - bookCleared;
}

// ───────────── گزارش‌ها ─────────────

extension LedgerReports on Ledger {
  static const _subtree = '''
    WITH RECURSIVE sub(id) AS (SELECT ? UNION ALL SELECT a.id FROM accounts a JOIN sub ON a.parent_id = sub.id)''';

  /// مانده حساب (با زیرحساب‌ها) با علامت طبیعی‌اش: صندوق مثبت یعنی پول داری،
  /// فروش مثبت یعنی فروخته‌ای. [to] انحصاری است.
  Money balanceOf(String accountId, {DateTime? from, DateTime? to}) {
    final a = _account(accountId);
    final r = db
        .select(
          '''$_subtree
      SELECT COALESCE(SUM(j.debit),0) d, COALESCE(SUM(j.credit),0) c
      FROM journal_lines j JOIN events e ON e.id = j.event_id
      WHERE j.account_id IN (SELECT id FROM sub) AND e.occurred_at >= ? AND e.occurred_at < ?''',
          [accountId, _from(from), _to(to)],
        )
        .first;
    final net = (r['d'] as int) - (r['c'] as int);
    return Money.fromRial(
      AccountType.values.byName(a['type'] as String).debitNormal ? net : -net,
    );
  }

  Money balance(SysAccount a, {DateTime? from, DateTime? to}) =>
      balanceOf(a.id, from: from, to: to);

  /// مثبت = طرف به ما بدهکار است؛ منفی = ما به او بدهکاریم. چک‌های در جریان حساب نمی‌شوند.
  Money partyBalance(String partyId, {DateTime? to}) {
    final r = db
        .select(
          '''SELECT COALESCE(SUM(j.debit),0) - COALESCE(SUM(j.credit),0) n
      FROM journal_lines j JOIN events e ON e.id = j.event_id
      WHERE j.party_id = ? AND j.account_id IN (?, ?) AND e.occurred_at < ?''',
          [partyId, SysAccount.receivables.id, SysAccount.payables.id, _to(to)],
        )
        .first;
    return Money.fromRial(r['n'] as int);
  }

  /// همه طرف حساب‌هایی که مانده دارند: مثبت بدهکار، منفی طلبکار.
  Map<String, Money> partyBalances() => {
    for (final r in db.select(
      '''SELECT party_id, SUM(debit) - SUM(credit) n FROM journal_lines
            WHERE party_id IS NOT NULL AND account_id IN (?, ?) GROUP BY party_id HAVING n <> 0''',
      [SysAccount.receivables.id, SysAccount.payables.id],
    ))
      r['party_id'] as String: Money.fromRial(r['n'] as int),
  };

  /// صورتحساب طرف حساب با مانده لحظه‌ای.
  List<LedgerEntry> partyStatement(
    String partyId, {
    DateTime? from,
    DateTime? to,
  }) {
    var running = from == null ? 0 : partyBalance(partyId, to: from).rialInt;
    return [
      for (final r in db.select(
        '''SELECT e.id, e.occurred_at, e.kind, e.seq, e.note,
            SUM(j.debit) d, SUM(j.credit) c
          FROM journal_lines j JOIN events e ON e.id = j.event_id
          WHERE j.party_id = ? AND j.account_id IN (?, ?) AND e.occurred_at >= ? AND e.occurred_at < ?
          GROUP BY e.id ORDER BY e.occurred_at, e.rowid''',
        [
          partyId,
          SysAccount.receivables.id,
          SysAccount.payables.id,
          _from(from),
          _to(to),
        ],
      ))
        _entry(r, running += (r['d'] as int) - (r['c'] as int)),
    ];
  }

  /// دفتر یک حساب (معین/کل) با مانده لحظه‌ای (مثبت = بدهکار).
  List<LedgerEntry> accountLedger(
    String accountId, {
    DateTime? from,
    DateTime? to,
  }) {
    _account(accountId);
    var running = 0;
    if (from != null) {
      final r = db
          .select(
            '''$_subtree SELECT COALESCE(SUM(j.debit) - SUM(j.credit),0) n
          FROM journal_lines j JOIN events e ON e.id = j.event_id
          WHERE j.account_id IN (SELECT id FROM sub) AND e.occurred_at < ?''',
            [accountId, _from(from)],
          )
          .first;
      running = r['n'] as int;
    }
    return [
      for (final r in db.select(
        '''$_subtree SELECT e.id, e.occurred_at, e.kind, e.seq, e.note,
            SUM(j.debit) d, SUM(j.credit) c
          FROM journal_lines j JOIN events e ON e.id = j.event_id
          WHERE j.account_id IN (SELECT id FROM sub) AND e.occurred_at >= ? AND e.occurred_at < ?
          GROUP BY e.id ORDER BY e.occurred_at, e.rowid''',
        [accountId, _from(from), _to(to)],
      ))
        _entry(r, running += (r['d'] as int) - (r['c'] as int)),
    ];
  }

  LedgerEntry _entry(Row r, int running) => LedgerEntry(
    eventId: r['id'] as String,
    date: DateTime.parse(r['occurred_at'] as String),
    kind: LedgerKind.values.byName(r['kind'] as String),
    seq: r['seq'] as int?,
    debit: Money.fromRial(r['d'] as int),
    credit: Money.fromRial(r['c'] as int),
    balance: Money.fromRial(running),
    note: r['note'] as String?,
  );

  /// تراز آزمایشی: گردش هر حساب، با جمع زیرحساب‌ها در حساب‌های بالاتر.
  TrialBalance trialBalance({DateTime? from, DateTime? to}) {
    final accounts = db.select(
      'SELECT id, code, name, type, parent_id FROM accounts ORDER BY code',
    );
    final own = {
      for (final r in db.select(
        '''SELECT j.account_id, SUM(j.debit) d, SUM(j.credit) c
          FROM journal_lines j JOIN events e ON e.id = j.event_id
          WHERE e.occurred_at >= ? AND e.occurred_at < ? GROUP BY j.account_id''',
        [_from(from), _to(to)],
      ))
        r['account_id'] as String: (r['d'] as int, r['c'] as int),
    };
    final parent = {
      for (final a in accounts) a['id'] as String: a['parent_id'] as String?,
    };
    final total = <String, (int, int)>{};
    for (final e in own.entries) {
      String? id = e.key;
      while (id != null) {
        final (d, c) = total[id] ?? (0, 0);
        total[id] = (d + e.value.$1, c + e.value.$2);
        id = parent[id];
      }
    }
    int level(String id) {
      var n = 0;
      for (var p = parent[id]; p != null; p = parent[p]) {
        n++;
      }
      return n;
    }

    return TrialBalance([
      for (final a in accounts)
        if (total.containsKey(a['id']))
          TrialRow(
            accountId: a['id'] as String,
            code: a['code'] as String,
            name: a['name'] as String,
            type: AccountType.values.byName(a['type'] as String),
            level: level(a['id'] as String),
            debit: Money.fromRial(total[a['id']]!.$1),
            credit: Money.fromRial(total[a['id']]!.$2),
          ),
    ]);
  }

  IncomeStatement incomeStatement({DateTime? from, DateTime? to}) {
    Money b(SysAccount a) => balance(a, from: from, to: to);
    final expenses = <String, Money>{};
    for (final r in db.select(
      '''WITH RECURSIVE sub(id) AS (SELECT ? UNION ALL
          SELECT a.id FROM accounts a JOIN sub ON a.parent_id = sub.id)
        SELECT id, name FROM accounts WHERE id IN (SELECT id FROM sub) AND id <> ? ORDER BY code''',
      [SysAccount.expenses.id, SysAccount.expenses.id],
    )) {
      final hasChildren = db.select(
        'SELECT 1 FROM accounts WHERE parent_id = ?',
        [r['id']],
      ).isNotEmpty;
      if (hasChildren) continue;
      final v = balanceOf(r['id'] as String, from: from, to: to);
      if (!v.isZero) expenses[r['name'] as String] = v;
    }
    return IncomeStatement(
      sales: b(SysAccount.sales),
      salesReturns: -b(SysAccount.salesReturns),
      salesDiscounts: -b(SysAccount.salesDiscounts),
      serviceIncome: b(SysAccount.serviceIncome),
      otherIncome:
          b(SysAccount.incomes) -
          b(SysAccount.sales) -
          b(SysAccount.salesReturns) -
          b(SysAccount.salesDiscounts) -
          b(SysAccount.serviceIncome),
      costOfSales: b(SysAccount.costOfSales),
      expenses: expenses,
    );
  }

  /// سود (درآمدها منهای همه هزینه‌ها) در بازه.
  Money profit({DateTime? from, DateTime? to}) =>
      balance(SysAccount.incomes, from: from, to: to) -
      balance(SysAccount.costOfSales, from: from, to: to) -
      balance(SysAccount.expenses, from: from, to: to);

  BalanceSheet balanceSheet({DateTime? asOf}) => BalanceSheet(
    assets: balance(SysAccount.assets, to: asOf),
    liabilities: balance(SysAccount.liabilities, to: asOf),
    equity: balance(SysAccount.equity, to: asOf),
    currentProfit: profit(to: asOf),
  );

  VatReport vatReport({DateTime? from, DateTime? to}) => VatReport(
    balance(SysAccount.vatPayable, from: from, to: to),
    balance(SysAccount.vatReceivable, from: from, to: to),
  );

  // ───────────── انبار ─────────────

  // ───────────── طرف حساب‌ها و رویدادها ─────────────

  PartyInfo party(String id) {
    final r = db.select('SELECT * FROM parties WHERE id = ?', [id]);
    if (r.isEmpty) throw const LedgerException('طرف حساب پیدا نشد.');
    return _partyInfo(r.first);
  }

  List<PartyInfo> parties({String? query, bool includeArchived = false}) {
    final q = query == null ? '' : _norm(query);
    return [
      for (final r in db.select('SELECT * FROM parties ORDER BY name'))
        if ((includeArchived || r['archived'] == 0) &&
            (q.isEmpty ||
                _norm(r['name'] as String).contains(q) ||
                ((r['phone'] as String?) ?? '').contains(toEnDigits(q))))
          _partyInfo(r),
    ];
  }

  PartyInfo _partyInfo(Row r) => PartyInfo(
    id: r['id'] as String,
    name: r['name'] as String,
    phone: r['phone'] as String?,
    creditLimit: r['credit_limit'] == null
        ? null
        : Money.fromRial(r['credit_limit'] as int),
    archived: r['archived'] == 1,
  );

  /// رویدادها، تازه‌ترین اول. [from] شامل، [to] انحصاری.
  List<EventInfo> events({
    DateTime? from,
    DateTime? to,
    String? partyId,
    Set<LedgerKind>? kinds,
    int limit = 200,
  }) => [
    for (final r in db.select(
      '''SELECT e.*, p.name party_name,
          EXISTS (SELECT 1 FROM events x WHERE x.reverses_id = e.id) reversed
        FROM events e LEFT JOIN parties p ON p.id = e.party_id
        WHERE e.occurred_at >= ? AND e.occurred_at < ? AND (? IS NULL OR e.party_id = ?)
        ORDER BY e.occurred_at DESC, e.rowid DESC LIMIT ?''',
      [_from(from), _to(to), partyId, partyId, limit],
    ))
      if (kinds == null ||
          kinds.contains(LedgerKind.values.byName(r['kind'] as String)))
        _eventInfo(r),
  ];

  EventInfo event(String id) {
    final r = db.select(
      '''SELECT e.*, p.name party_name,
          EXISTS (SELECT 1 FROM events x WHERE x.reverses_id = e.id) reversed
        FROM events e LEFT JOIN parties p ON p.id = e.party_id WHERE e.id = ?''',
      [id],
    );
    if (r.isEmpty) throw const LedgerException('این رویداد پیدا نشد.');
    return _eventInfo(r.first);
  }

  EventInfo _eventInfo(Row r) => EventInfo(
    id: r['id'] as String,
    kind: LedgerKind.values.byName(r['kind'] as String),
    seq: r['seq'] as int?,
    date: DateTime.parse(r['occurred_at'] as String),
    amount: Money.fromRial(r['amount'] as int),
    paid: Money.fromRial(r['paid'] as int),
    gross: Money.fromRial(r['gross'] as int),
    discount: Money.fromRial(r['discount'] as int),
    tax: Money.fromRial(r['tax'] as int),
    additions: Money.fromRial(r['additions'] as int),
    isReversal: r['reverses_id'] != null,
    isReversed: r['reversed'] == 1,
    partyId: r['party_id'] as String?,
    partyName: r['party_name'] as String?,
    note: r['note'] as String?,
    source: DraftSource.values.asNameMap()[r['source']] ?? DraftSource.user,
  );

  /// از هر کالای یک فاکتور، چقدرش قبلاً برگشت خورده (برگشتی‌های باطل‌شده حساب نمی‌شوند).
  Map<String, Qty> returnedQty(String eventId) => {
    for (final r in db.select(
      '''SELECT l.item_id, SUM(l.qty_milli) q FROM event_lines l JOIN events e ON e.id = l.event_id
        WHERE e.ref_event_id = ? AND e.reverses_id IS NULL
          AND e.kind IN ('saleReturn', 'purchaseReturn')
          AND NOT EXISTS (SELECT 1 FROM events x WHERE x.reverses_id = e.id)
        GROUP BY l.item_id''',
      [eventId],
    ))
      r['item_id'] as String: Qty.milli(r['q'] as int),
  };

  List<EventLineInfo> eventLines(String eventId) => [
    for (final r in db.select(
      '''SELECT l.*, i.name, i.unit FROM event_lines l JOIN items i ON i.id = l.item_id
        WHERE l.event_id = ? ORDER BY l.line_no''',
      [eventId],
    ))
      EventLineInfo(
        r['item_id'] as String,
        r['name'] as String,
        r['unit'] as String,
        Qty.milli(r['qty_milli'] as int),
        Money.fromRial(r['unit_price'] as int),
        Money.fromRial(r['discount'] as int),
        Money.fromRial(r['tax'] as int),
        Money.fromRial(r['net'] as int),
      ),
  ];

  /// جمع طلب‌ها (مثبت) و بدهی‌ها (مثبت) از همه طرف حساب‌ها.
  (Money owedToUs, Money weOwe) partyTotals() {
    var a = Money.zero, b = Money.zero;
    for (final v in partyBalances().values) {
      if (v.isNegative) {
        b -= v;
      } else {
        a += v;
      }
    }
    return (a, b);
  }

  ItemInfo item(String id) => _itemInfo(_item(id));

  /// کالاها و خدمت‌ها. [query] در اسم، کد و بارکد جست‌وجو می‌کند
  /// (ی/ي و ک/ك و نیم‌فاصله یکی حساب می‌شوند).
  List<ItemInfo> items({
    String? query,
    ItemKind? kind,
    bool includeArchived = false,
  }) {
    final q = query == null ? '' : _norm(query);
    return [
      for (final r in db.select('SELECT * FROM items ORDER BY name'))
        if ((includeArchived || r['archived'] == 0) &&
            (kind == null || r['kind'] == kind.name) &&
            (q.isEmpty ||
                _norm(r['name'] as String).contains(q) ||
                r['barcode'] == query!.trim() ||
                r['code'] == query.trim()))
          _itemInfo(r),
    ];
  }

  ItemInfo _itemInfo(Row r) => ItemInfo(
    id: r['id'] as String,
    name: r['name'] as String,
    unit: r['unit'] as String,
    kind: ItemKind.values.byName(r['kind'] as String),
    salePrice: r['sale_price'] == null
        ? null
        : Money.fromRial(r['sale_price'] as int),
    purchasePrice: r['purchase_price'] == null
        ? null
        : Money.fromRial(r['purchase_price'] as int),
    barcode: r['barcode'] as String?,
    code: r['code'] as String?,
    minStock: r['min_stock'] == null ? null : Qty.milli(r['min_stock'] as int),
    taxExempt: r['tax_exempt'] == 1,
    archived: r['archived'] == 1,
  );

  static String _norm(String s) => s
      .trim()
      .replaceAll('ي', 'ی')
      .replaceAll('ك', 'ک')
      .replaceAll('\u200c', ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .toLowerCase();

  List<WarehouseInfo> warehouses() => [
    for (final r in db.select(
      "SELECT id, name FROM warehouses WHERE archived = 0 ORDER BY id = 'wh:main' DESC, name",
    ))
      WarehouseInfo(r['id'] as String, r['name'] as String),
  ];

  /// موجودی یک کالا در یک انبار، یا جمع همه انبارها.
  StockLevel stock(String itemId, {String? warehouseId}) {
    final r = db.select(
      'SELECT COALESCE(SUM(qty_milli),0) q, COALESCE(SUM(value),0) v FROM stock_balances '
      'WHERE item_id = ? AND (? IS NULL OR warehouse_id = ?)',
      [itemId, warehouseId, warehouseId],
    ).first;
    return StockLevel(Qty.milli(r['q'] as int), Money.fromRial(r['v'] as int));
  }

  /// فهرست موجودی همه کالاها (بایگانی‌نشده).
  List<StockRow> stockList({String? warehouseId, bool onlyLow = false}) {
    final rows = [
      for (final r in db.select(
        '''SELECT i.id, i.name, i.unit, i.min_stock,
            COALESCE(SUM(b.qty_milli),0) q, COALESCE(SUM(b.value),0) v
          FROM items i LEFT JOIN stock_balances b ON b.item_id = i.id AND (? IS NULL OR b.warehouse_id = ?)
          WHERE i.kind = 'goods' AND i.archived = 0 GROUP BY i.id ORDER BY i.name''',
        [warehouseId, warehouseId],
      ))
        StockRow(
          r['id'] as String,
          r['name'] as String,
          r['unit'] as String,
          StockLevel(Qty.milli(r['q'] as int), Money.fromRial(r['v'] as int)),
          r['min_stock'] == null ? null : Qty.milli(r['min_stock'] as int),
        ),
    ];
    return onlyLow ? rows.where((r) => r.isLow).toList() : rows;
  }

  /// کاردکس کالا: همه ورود و خروج‌ها با مانده لحظه‌ای.
  List<KardexEntry> kardex(String itemId, {String? warehouseId}) {
    _item(itemId);
    var q = 0, v = 0;
    return [
      for (final r in db.select(
        '''SELECT m.event_id, m.occurred_at, e.kind, m.warehouse_id, m.qty_milli, m.value
          FROM stock_moves m JOIN events e ON e.id = m.event_id
          WHERE m.item_id = ? AND (? IS NULL OR m.warehouse_id = ?)
          ORDER BY m.occurred_at, m.rowid''',
        [itemId, warehouseId, warehouseId],
      ))
        KardexEntry(
          eventId: r['event_id'] as String,
          date: DateTime.parse(r['occurred_at'] as String),
          kind: LedgerKind.values.byName(r['kind'] as String),
          warehouseId: r['warehouse_id'] as String,
          qty: Qty.milli(r['qty_milli'] as int),
          value: Money.fromRial(r['value'] as int),
          balanceQty: Qty.milli(q += r['qty_milli'] as int),
          balanceValue: Money.fromRial(v += r['value'] as int),
        ),
    ];
  }

  // ───────────── چک ─────────────

  List<ChequeInfo> cheques({
    bool? incoming,
    Set<String>? statuses,
    DateTime? dueBefore,
    String? partyId,
  }) => [
    for (final r in db.select('SELECT * FROM cheques ORDER BY due_date'))
      if ((incoming == null || (r['direction'] == 'in') == incoming) &&
          (partyId == null ||
              r['party_id'] == partyId ||
              r['holder_id'] == partyId) &&
          (statuses == null || statuses.contains(r['status'])) &&
          (dueBefore == null ||
              DateTime.parse(r['due_date'] as String).isBefore(dueBefore)))
        ChequeInfo(
          id: r['id'] as String,
          incoming: r['direction'] == 'in',
          number: r['number'] as String,
          bank: r['bank'] as String,
          dueDate: DateTime.parse(r['due_date'] as String),
          amount: Money.fromRial(r['amount'] as int),
          partyId: r['party_id'] as String,
          status: r['status'] as String,
          holderId: r['holder_id'] as String?,
        ),
  ];

  /// چک‌هایی که هنوز تکلیفشان روشن نیست و تا [days] روز آینده سررسید دارند.
  List<ChequeInfo> chequesDue({int days = 7}) => cheques(
    statuses: {'inHand', 'deposited', 'issued'},
    dueBefore: _clock().add(Duration(days: days + 1)),
  );

  // ───────────── مغایرت‌گیری با طرف حساب ─────────────

  /// صورتحساب طرف را با دفتر خودمان مقایسه می‌کند. هر سطر او با سطری از ما
  /// که همان مبلغ را دارد و تاریخش حداکثر [toleranceDays] روز فاصله دارد جفت
  /// می‌شود (نزدیک‌ترین تاریخ اول). بعد سطرهای هم‌تاریخِ ناهم‌مبلغ «مغایرت مبلغ»اند.
  /// این مقایسه قطعی است؛ هوش مصنوعی فقط صورتحساب طرف را به [theirs] تبدیل می‌کند.
  PartyReconciliation reconcileParty(
    String partyId,
    List<CounterpartEntry> theirs, {
    DateTime? from,
    DateTime? to,
    int toleranceDays = 3,
  }) {
    _requireParty(partyId);
    final ours = partyStatement(partyId, from: from, to: to);
    final freeOurs = List<LedgerEntry?>.of(ours);
    final freeTheirs = List<CounterpartEntry?>.of(theirs);
    int days(DateTime a, DateTime b) => a.difference(b).inHours.abs() ~/ 24;
    Money net(LedgerEntry e) => e.debit - e.credit;

    List<(LedgerEntry, CounterpartEntry)> pair(
      bool Function(LedgerEntry, CounterpartEntry) ok,
    ) {
      final out = <(LedgerEntry, CounterpartEntry)>[];
      for (var i = 0; i < freeTheirs.length; i++) {
        final t = freeTheirs[i];
        if (t == null) continue;
        int? best;
        for (var j = 0; j < freeOurs.length; j++) {
          final o = freeOurs[j];
          if (o == null || !ok(o, t)) continue;
          if (best == null ||
              days(o.date, t.date) < days(freeOurs[best]!.date, t.date)) {
            best = j;
          }
        }
        if (best != null) {
          out.add((freeOurs[best]!, t));
          freeOurs[best] = null;
          freeTheirs[i] = null;
        }
      }
      return out;
    }

    final matched = pair(
      (o, t) => net(o) == t.amount && days(o.date, t.date) <= toleranceDays,
    );
    final mismatch = pair(
      (o, t) =>
          days(o.date, t.date) <= toleranceDays &&
          !net(o).isZero &&
          (net(o).isNegative == t.amount.isNegative),
    );
    final opening = from == null ? Money.zero : partyBalance(partyId, to: from);
    return PartyReconciliation(
      matched: matched,
      amountMismatch: mismatch,
      onlyOurs: freeOurs.whereType<LedgerEntry>().toList(),
      onlyTheirs: freeTheirs.whereType<CounterpartEntry>().toList(),
      ourBalance: ours.isEmpty ? opening : ours.last.balance,
      theirBalance: theirs.fold(opening, (s, e) => s + e.amount),
    );
  }

  // ───────────── مغایرت‌گیری بانکی ─────────────

  /// سطرهای حساب بانکی که هنوز با صورتحساب بانک تطبیق نخورده‌اند.
  List<BankLine> unreconciledLines(String bankAccountId) {
    _requireMoneyAccount(bankAccountId);
    return [
      for (final r in db.select(
        '''SELECT j.id, e.occurred_at, e.kind, j.debit, j.credit, COALESCE(j.memo, e.note) memo
          FROM journal_lines j JOIN events e ON e.id = j.event_id
          WHERE j.account_id = ? AND j.id NOT IN (SELECT journal_line_id FROM reconciled_lines)
          ORDER BY e.occurred_at, e.rowid''',
        [bankAccountId],
      ))
        BankLine(
          r['id'] as String,
          DateTime.parse(r['occurred_at'] as String),
          Money.fromRial((r['debit'] as int) - (r['credit'] as int)),
          LedgerKind.values.byName(r['kind'] as String),
          r['memo'] as String?,
        ),
    ];
  }

  /// مانده تطبیق‌خورده تا حالا.
  Money reconciledBalance(String bankAccountId) {
    final r = db
        .select(
          '''SELECT COALESCE(SUM(j.debit) - SUM(j.credit), 0) n FROM journal_lines j
        JOIN reconciled_lines x ON x.journal_line_id = j.id WHERE j.account_id = ?''',
          [bankAccountId],
        )
        .first;
    return Money.fromRial(r['n'] as int);
  }

  /// سطرهای [lineIds] را که در صورتحساب بانک دیده‌ای علامت بزن. اگر مانده
  /// حاصل با [statementBalance] برابر باشد (یا [force])، تطبیق ذخیره می‌شود.
  /// اختلاف یعنی چیزی در دفتر نیست (مثلاً کارمزد بانک) یا اشتباه وارد شده.
  ReconcileResult reconcile({
    required String bankAccountId,
    required DateTime statementDate,
    required Money statementBalance,
    required List<String> lineIds,
    bool force = false,
  }) {
    final open = {
      for (final l in unreconciledLines(bankAccountId)) l.journalLineId: l,
    };
    var cleared = reconciledBalance(bankAccountId);
    for (final id in lineIds) {
      final l = open[id];
      if (l == null) {
        throw const LedgerException(
          'یکی از سطرها مال این حساب نیست یا قبلاً تطبیق خورده.',
        );
      }
      cleared += l.amount;
    }
    final ok = cleared == statementBalance;
    if (!ok && !force) return ReconcileResult(cleared, statementBalance, false);
    _tx(() {
      final sid = Ledger._uuid();
      db.execute(
        'INSERT INTO bank_statements (id, account_id, statement_date, closing_balance, created_at, device_id) '
        'VALUES (?,?,?,?,?,?)',
        [
          sid,
          bankAccountId,
          Ledger._ts(statementDate),
          statementBalance.rialInt,
          Ledger._ts(_clock()),
          deviceId,
        ],
      );
      final st = db.prepare(
        'INSERT INTO reconciled_lines (journal_line_id, statement_id) VALUES (?,?)',
      );
      for (final id in lineIds) {
        st.execute([id, sid]);
      }
      st.close();
      _audit('reconcile', 'bank_statement', sid, {
        'account': bankAccountId,
        'lines': lineIds.length,
        'forced': !ok,
      });
    });
    return ReconcileResult(cleared, statementBalance, true);
  }

  // ───────────── سلامت دفاتر ─────────────

  /// بررسی سلامت دفاتر. خالی یعنی همه چیز درست است.
  List<String> verify() {
    final problems = <String>[];
    final tb = db
        .select(
          'SELECT COALESCE(SUM(debit),0) d, COALESCE(SUM(credit),0) c FROM journal_lines',
        )
        .first;
    if (tb['d'] != tb['c']) {
      problems.add('تراز آزمایشی برابر نیست: ${tb['d']} ≠ ${tb['c']}');
    }

    for (final r in db.select(
      'SELECT event_id FROM journal_lines GROUP BY event_id HAVING SUM(debit) <> SUM(credit)',
    )) {
      problems.add('سند رویداد ${r['event_id']} تراز نیست');
    }

    for (final r in db.select('''
      SELECT m.item_id, m.warehouse_id FROM
        (SELECT item_id, warehouse_id, SUM(qty_milli) q, SUM(value) v FROM stock_moves GROUP BY 1, 2) m
      LEFT JOIN stock_balances b ON b.item_id = m.item_id AND b.warehouse_id = m.warehouse_id
      WHERE m.q <> COALESCE(b.qty_milli,0) OR m.v <> COALESCE(b.value,0)
      UNION
      SELECT b.item_id, b.warehouse_id FROM stock_balances b
      WHERE NOT EXISTS (SELECT 1 FROM stock_moves m WHERE m.item_id = b.item_id AND m.warehouse_id = b.warehouse_id)
        AND (b.qty_milli <> 0 OR b.value <> 0)''')) {
      problems.add(
        'خلاصه موجودی کالای ${r['item_id']} در انبار ${r['warehouse_id']} با حرکت‌ها نمی‌خواند',
      );
    }

    void same(String what, int a, Money b) {
      if (a != b.rialInt) {
        problems.add('$what ($a) با حسابش (${b.rialInt}) برابر نیست');
      }
    }

    same(
      'ارزش انبار',
      db
              .select('SELECT COALESCE(SUM(value),0) v FROM stock_balances')
              .first['v']
          as int,
      balance(SysAccount.inventory),
    );
    int cheques(String dir, String status) =>
        db.select(
              'SELECT COALESCE(SUM(amount),0) v FROM cheques WHERE direction = ? AND status = ?',
              [dir, status],
            ).first['v']
            as int;
    same(
      'چک‌های در دست',
      cheques('in', 'inHand'),
      balance(SysAccount.notesReceivable),
    );
    same(
      'چک‌های خوابانده',
      cheques('in', 'deposited'),
      balance(SysAccount.chequesInCollection),
    );
    same(
      'چک‌های صادره',
      cheques('out', 'issued'),
      balance(SysAccount.notesPayable),
    );
    return problems;
  }

  static String _from(DateTime? d) => d == null ? '' : Ledger._ts(d);
  static String _to(DateTime? d) => d == null ? '9999' : Ledger._ts(d);
}

extension on Money {
  Money operator -() => Money.zero - this;
}
