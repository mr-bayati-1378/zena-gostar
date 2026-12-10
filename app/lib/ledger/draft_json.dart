/// پیش‌نویس ↔ JSON. این همان «زبان ابزار» دستیار هوشمند و OCR است:
/// مدل فقط JSON پیش‌نویس می‌سازد، موتور آن را می‌خواند، پیش‌نمایش می‌دهد و
/// پس از تأیید کاربر ثبت می‌کند. مدل هیچ‌وقت مستقیم چیزی ثبت نمی‌کند.
///
/// قرارداد: مبلغ‌ها عدد صحیح به ریال (`*_rial`)، مقدار متن اعشاری ("2.5")،
/// تاریخ ISO-8601، شناسه‌ها همان UUIDهای دیتابیس.
library;

import '../core/money.dart';
import '../core/quantity.dart';
import 'drafts.dart';

Map<String, Object?> draftToJson(EventDraft d) => {
  'kind': d.kind.name,
  if (d.note != null) 'note': d.note,
  if (d.occurredAt != null) 'at': d.occurredAt!.toUtc().toIso8601String(),
  'source': d.source.name,
  ...switch (d) {
    InvoiceDraft() => {
      'lines': [for (final l in d.lines) _lineToJson(l)],
      'payments': [for (final p in d.payments) _settlementToJson(p)],
      if (d.partyId != null) 'party': d.partyId,
      'warehouse': d.warehouseId,
      if (d.invoiceDiscount != null)
        'invoice_discount': _discountToJson(d.invoiceDiscount!),
      if (d.additions != null) 'additions_rial': d.additions!.rialInt,
      if (d is SaleDraft && d.allowNegativeStock) 'allow_negative_stock': true,
      if (d is SaleReturnDraft && d.originalId != null)
        'original': d.originalId,
      if (d is PurchaseReturnDraft && d.originalId != null)
        'original': d.originalId,
    },
    ServiceDraft() => {
      'amount_rial': d.amount.rialInt,
      'payments': [for (final p in d.payments) _settlementToJson(p)],
      if (d.partyId != null) 'party': d.partyId,
    },
    ReceiveDraft() => {
      'payments': [for (final p in d.payments) _settlementToJson(p)],
      if (d.partyId != null) 'party': d.partyId,
    },
    PayDraft() => {
      'payments': [for (final p in d.payments) _settlementToJson(p)],
      'party': d.partyId,
    },
    ExpenseDraft() => {
      'amount_rial': d.amount.rialInt,
      'account': d.accountId,
      'payments': [for (final p in d.payments) _settlementToJson(p)],
      if (d.partyId != null) 'party': d.partyId,
    },
    TransferDraft() => {
      'from': d.fromWarehouseId,
      'to': d.toWarehouseId,
      'lines': [for (final l in d.lines) _stockToJson(l)],
    },
    ConsumeDraft() => {
      'warehouse': d.warehouseId,
      'lines': [for (final l in d.lines) _stockToJson(l)],
    },
    ProduceDraft() => {
      'warehouse': d.warehouseId,
      'inputs': [for (final l in d.inputs) _stockToJson(l)],
      'output': d.outputItemId,
      'output_qty': d.outputQty.value.toString(),
      if (d.allowNegativeStock) 'allow_negative_stock': true,
    },
    StockCountDraft() => {
      'warehouse': d.warehouseId,
      'counts': {
        for (final e in d.counts.entries) e.key: e.value.value.toString(),
      },
    },
    OpeningStockDraft() => {
      'warehouse': d.warehouseId,
      'lines': [
        for (final l in d.lines)
          {
            'item': l.itemId,
            'qty': l.qty.value.toString(),
            'cost_rial': l.unitCost.rialInt,
          },
      ],
    },
    OpeningMoneyDraft() => {
      'account': d.accountId,
      'amount_rial': d.amount.rialInt,
    },
    OpeningPartyDraft() => {
      'party': d.partyId,
      'balance_rial': d.balance.rialInt,
    },
    OwnerDraft() => {'account': d.accountId, 'amount_rial': d.amount.rialInt},
    ChequeActionDraft() => {
      'cheque': d.chequeId,
      'action': d.action.name,
      if (d.accountId != null) 'account': d.accountId,
    },
    JournalDraft() => {
      'lines': [
        for (final l in d.lines)
          {
            'account': l.accountId,
            if (l.partyId != null) 'party': l.partyId,
            if (l.debit != null) 'debit_rial': l.debit!.rialInt,
            if (l.credit != null) 'credit_rial': l.credit!.rialInt,
            if (l.memo != null) 'memo': l.memo,
          },
      ],
    },
  },
};

/// JSON را به پیش‌نویس تبدیل می‌کند. ورودی نامعتبر → [FormatException] فارسی.
EventDraft draftFromJson(Map<String, Object?> j) {
  final r = _R(j);
  final kind = LedgerKind.values.asNameMap()[r.str('kind')];
  if (kind == null) throw FormatException('نوع رویداد ناشناخته: ${j['kind']}');
  final note = r.optStr('note');
  final at = r.optDate('at');
  final source =
      DraftSource.values.asNameMap()[r.optStr('source') ?? 'user'] ??
      DraftSource.user;

  List<InvoiceLine> lines() => [
    for (final m in r.list('lines')) _lineFromJson(_R(m)),
  ];
  List<Settlement> pays() => [
    for (final m in r.optList('payments')) _settlementFromJson(_R(m)),
  ];
  List<StockLine> stock(String key) => [
    for (final m in r.list(key)) StockLine(_R(m).str('item'), _R(m).qty('qty')),
  ];
  final wh = r.optStr('warehouse');
  final disc = j['invoice_discount'] == null
      ? null
      : _discountFromJson(_R(j['invoice_discount']));
  final adds = r.optMoney('additions_rial');

  return switch (kind) {
    LedgerKind.sale => SaleDraft(
      lines: lines(),
      payments: pays(),
      partyId: r.optStr('party'),
      warehouseId: wh ?? 'wh:main', //
      invoiceDiscount: disc,
      additions: adds,
      allowNegativeStock: j['allow_negative_stock'] == true,
      note: note,
      occurredAt: at,
      source: source,
    ),
    LedgerKind.purchase => PurchaseDraft(
      lines: lines(),
      payments: pays(),
      partyId: r.optStr('party'),
      warehouseId: wh ?? 'wh:main', //
      invoiceDiscount: disc,
      additions: adds,
      note: note,
      occurredAt: at,
      source: source,
    ),
    LedgerKind.saleReturn => SaleReturnDraft(
      lines: lines(),
      payments: pays(),
      partyId: r.optStr('party'),
      warehouseId: wh ?? 'wh:main', //
      originalId: r.optStr('original'),
      note: note,
      occurredAt: at,
      source: source,
    ),
    LedgerKind.purchaseReturn => PurchaseReturnDraft(
      lines: lines(),
      payments: pays(),
      partyId: r.optStr('party'),
      warehouseId: wh ?? 'wh:main', //
      originalId: r.optStr('original'),
      note: note,
      occurredAt: at,
      source: source,
    ),
    LedgerKind.service => ServiceDraft(
      amount: r.money('amount_rial'),
      payments: pays(),
      partyId: r.optStr('party'), //
      note: note,
      occurredAt: at,
      source: source,
    ),
    LedgerKind.receive => ReceiveDraft(
      payments: pays(),
      partyId: r.optStr('party'),
      note: note,
      occurredAt: at,
      source: source,
    ),
    LedgerKind.pay => PayDraft(
      payments: pays(),
      partyId: r.str('party'),
      note: note,
      occurredAt: at,
      source: source,
    ),
    LedgerKind.expense => ExpenseDraft(
      amount: r.money('amount_rial'),
      accountId: r.str('account'), //
      payments: j.containsKey('payments') ? pays() : null,
      partyId: r.optStr('party'),
      note: note,
      occurredAt: at,
      source: source,
    ),
    LedgerKind.transfer => TransferDraft(
      fromWarehouseId: r.str('from'),
      toWarehouseId: r.str('to'),
      lines: stock('lines'), //
      note: note,
      occurredAt: at,
      source: source,
    ),
    LedgerKind.consume => ConsumeDraft(
      lines: stock('lines'),
      warehouseId: wh ?? 'wh:main',
      note: note,
      occurredAt: at,
      source: source,
    ),
    LedgerKind.produce => ProduceDraft(
      inputs: stock('inputs'),
      outputItemId: r.str('output'),
      outputQty: r.qty('output_qty'), //
      warehouseId: wh ?? 'wh:main',
      allowNegativeStock: j['allow_negative_stock'] == true,
      note: note,
      occurredAt: at,
      source: source,
    ),
    LedgerKind.stockCount => StockCountDraft(
      counts: {
        for (final e in r.map('counts').entries)
          e.key: _R({'q': e.value}).qty('q'),
      },
      warehouseId: wh ?? 'wh:main',
      note: note,
      occurredAt: at,
      source: source,
    ),
    LedgerKind.openingStock => OpeningStockDraft(
      lines: [
        for (final m in r.list('lines'))
          CostLine(
            itemId: _R(m).str('item'),
            qty: _R(m).qty('qty'),
            unitCost: _R(m).money('cost_rial'),
          ),
      ],
      warehouseId: wh ?? 'wh:main',
      note: note,
      occurredAt: at,
      source: source,
    ),
    LedgerKind.openingMoney => OpeningMoneyDraft(
      accountId: r.str('account'),
      amount: r.money('amount_rial'),
      note: note,
      occurredAt: at,
      source: source,
    ),
    LedgerKind.openingParty => OpeningPartyDraft(
      partyId: r.str('party'),
      balance: r.money('balance_rial'),
      note: note,
      occurredAt: at,
      source: source,
    ),
    LedgerKind.ownerIn || LedgerKind.ownerOut => OwnerDraft(
      amount: r.money('amount_rial'),
      withdraw: kind == LedgerKind.ownerOut, //
      accountId: r.optStr('account') ?? 'sys:cash',
      note: note,
      occurredAt: at,
      source: source,
    ),
    LedgerKind.chequeDeposit ||
    LedgerKind.chequeClear ||
    LedgerKind.chequeBounce ||
    LedgerKind.chequeReturn => ChequeActionDraft(
      chequeId: r.str('cheque'),
      action: ChequeAction.values.firstWhere((a) => a.kind == kind),
      accountId: r.optStr('account'),
      note: note,
      occurredAt: at,
      source: source,
    ),
    LedgerKind.journal => JournalDraft(
      lines: [
        for (final m in r.list('lines'))
          JournalDraftLine(
            accountId: _R(m).str('account'),
            partyId: _R(m).optStr('party'),
            debit: _R(m).optMoney('debit_rial'),
            credit: _R(m).optMoney('credit_rial'),
            memo: _R(m).optStr('memo'),
          ),
      ],
      note: note,
      occurredAt: at,
      source: source,
    ),
  };
}

Map<String, Object?> _lineToJson(InvoiceLine l) => {
  'item': l.itemId,
  'qty': l.qty.value.toString(),
  'price_rial': l.unitPrice.rialInt,
  if (l.discount != null) 'discount': _discountToJson(l.discount!),
  if (l.expiresOn != null) 'expires': l.expiresOn!.toUtc().toIso8601String(),
};

InvoiceLine _lineFromJson(_R r) => InvoiceLine(
  itemId: r.str('item'),
  qty: r.qty('qty'),
  unitPrice: r.money('price_rial'),
  discount: r.j['discount'] == null
      ? null
      : _discountFromJson(_R(r.j['discount'])),
  expiresOn: r.optDate('expires'),
);

Map<String, Object?> _stockToJson(StockLine l) => {
  'item': l.itemId,
  'qty': l.qty.value.toString(),
};

Map<String, Object?> _discountToJson(Discount d) =>
    d.bp != null ? {'percent_bp': d.bp} : {'amount_rial': d.amount!.rialInt};

Discount _discountFromJson(_R r) => r.j.containsKey('percent_bp')
    ? Discount.percentBp(r.int_('percent_bp'))
    : Discount.amount(r.money('amount_rial'));

Map<String, Object?> _settlementToJson(Settlement s) => switch (s) {
  MoneySettlement() => {
    'type': 'money',
    'account': s.accountId,
    'amount_rial': s.amount.rialInt,
  },
  NewCheque() => {
    'type': 'cheque',
    'number': s.number,
    'bank': s.bank,
    'due': s.dueDate.toUtc().toIso8601String(),
    'amount_rial': s.amount.rialInt,
    if (s.bankAccountId != null) 'bank_account': s.bankAccountId,
  },
  EndorseCheque() => {
    'type': 'endorse',
    'cheque': s.chequeId,
    'amount_rial': s.amount.rialInt,
  },
};

Settlement _settlementFromJson(_R r) => switch (r.str('type')) {
  'cash' => Settlement.cash(
    r.money('amount_rial'),
    accountId: r.optStr('account'),
  ),
  'bank' => Settlement.bank(
    r.money('amount_rial'),
    accountId: r.optStr('account'),
  ),
  'money' => MoneySettlement(r.str('account'), r.money('amount_rial')),
  'cheque' => NewCheque(
    number: r.str('number'),
    bank: r.str('bank'),
    dueDate: r.date('due'),
    amount: r.money('amount_rial'),
    bankAccountId: r.optStr('bank_account'),
  ),
  'endorse' => EndorseCheque(
    chequeId: r.str('cheque'),
    amount: r.money('amount_rial'),
  ),
  final t => throw FormatException('روش پرداخت ناشناخته: $t'),
};

/// خواننده سخت‌گیر: هر فیلد غلط یا جاافتاده خطای روشن می‌دهد.
class _R {
  _R(Object? o)
    : j = o is Map
          ? o.cast<String, Object?>()
          : throw const FormatException('ساختار نامعتبر');
  final Map<String, Object?> j;

  String str(String k) =>
      optStr(k) ?? (throw FormatException('فیلد «$k» لازم است'));
  String? optStr(String k) {
    final v = j[k];
    if (v == null) return null;
    if (v is! String || v.trim().isEmpty) {
      throw FormatException('فیلد «$k» باید متن باشد');
    }
    return v;
  }

  int int_(String k) {
    final v = j[k];
    if (v is int) return v;
    if (v is String && int.tryParse(v) != null) return int.parse(v);
    throw FormatException('فیلد «$k» باید عدد صحیح باشد');
  }

  Money money(String k) => Money.fromRial(int_(k));
  Money? optMoney(String k) => j[k] == null ? null : money(k);

  Qty qty(String k) {
    final v = j[k];
    final q = v is int ? Qty.of(v) : (v is String ? Qty.tryParse(v) : null);
    if (q == null) {
      throw FormatException('فیلد «$k» باید مقدار با حداکثر سه رقم اعشار باشد');
    }
    return q;
  }

  DateTime date(String k) =>
      optDate(k) ?? (throw FormatException('فیلد «$k» لازم است'));
  DateTime? optDate(String k) {
    final v = j[k];
    if (v == null) return null;
    final d = v is String ? DateTime.tryParse(v) : null;
    if (d == null) throw FormatException('فیلد «$k» باید تاریخ باشد');
    return d;
  }

  List<Object?> list(String k) {
    final v = j[k];
    if (v is! List || v.isEmpty) {
      throw FormatException('فیلد «$k» باید فهرست غیرخالی باشد');
    }
    return v;
  }

  List<Object?> optList(String k) {
    final v = j[k];
    if (v == null) return const [];
    if (v is! List) throw FormatException('فیلد «$k» باید فهرست باشد');
    return v;
  }

  Map<String, Object?> map(String k) {
    final v = j[k];
    if (v is! Map) throw FormatException('فیلد «$k» باید شیء باشد');
    return v.cast<String, Object?>();
  }
}
