part of 'ledger.dart';

/// تبدیل پیش‌نویس به «ثبت» (سند + حرکت انبار + چک)، بدون نوشتن در دیتابیس.
/// قاعده‌های حسابداری هر رویداد همین‌جا و فقط همین‌جاست.
extension _Build on Ledger {
  _Posting _build(EventDraft d) => switch (d) {
    SaleDraft() => _sale(d),
    PurchaseDraft() => _purchase(d),
    SaleReturnDraft() => _saleReturn(d),
    PurchaseReturnDraft() => _purchaseReturn(d),
    ServiceDraft() => _service(d),
    ReceiveDraft() => _receive(d),
    PayDraft() => _pay(d),
    ExpenseDraft() => _expense(d),
    TransferDraft() => _transfer(d),
    ConsumeDraft() => _consume(d),
    ProduceDraft() => _produce(d),
    StockCountDraft() => _count(d),
    OpeningStockDraft() => _openingStock(d),
    OpeningMoneyDraft() => _openingMoney(d),
    OpeningPartyDraft() => _openingParty(d),
    OwnerDraft() => _owner(d),
    ChequeActionDraft() => _chequeAction(d),
    JournalDraft() => _journal(d),
  };

  // ───────────── فاکتورها ─────────────

  /// فروش: بستانکار فروش/درآمد خدمات (ناخالص)، بدهکار تخفیفات، بستانکار مالیات
  /// و اضافات؛ بدهکار روش‌های دریافت و باقی به حساب مشتری؛ بهای تمام‌شده از انبار.
  _Posting _sale(SaleDraft d) {
    final p = _invoiceStart(d);
    final calc = p.calc!;
    var cogs = 0;
    for (var i = 0; i < d.lines.length; i++) {
      final l = d.lines[i], c = calc.lines[i], item = _item(l.itemId);
      final goods = item['kind'] == 'goods';
      p.crS(goods ? SysAccount.sales : SysAccount.serviceIncome, c.gross);
      p.drS(SysAccount.salesDiscounts, c.discount);
      if (goods) {
        cogs += _take(
          p,
          l.itemId,
          d.warehouseId,
          l.qty.milli,
          strict: !d.allowNegativeStock,
        );
      }
      p.lines.add(_line(l, c));
    }
    p.crS(SysAccount.vatPayable, calc.tax);
    p.crS(SysAccount.additionsIncome, calc.additions);
    _settleIn(p, d.payments, d.partyId);
    _customerOwes(p, calc.total - p.paid, d.partyId);
    p.drS(SysAccount.cogs, cogs);
    p.crS(SysAccount.inventory, cogs);
    return p;
  }

  /// خرید: کالا به بهای خالص (بعد از تخفیف، به‌اضافه سهم کرایه) وارد انبار؛
  /// مالیات خرید جدا؛ بستانکار روش‌های پرداخت و باقی بدهی به فروشنده.
  _Posting _purchase(PurchaseDraft d) {
    final p = _invoiceStart(d, allocateAdditions: true);
    final calc = p.calc!;
    for (var i = 0; i < d.lines.length; i++) {
      final l = d.lines[i], c = calc.lines[i], item = _item(l.itemId);
      final cost = c.net + c.addition;
      if (item['kind'] == 'goods') {
        p.drS(SysAccount.inventory, cost);
        _put(p, l.itemId, d.warehouseId, l.qty.milli, cost);
      } else {
        p.drS(SysAccount.boughtServices, cost);
      }
      p.lines.add(_line(l, c));
    }
    p.drS(SysAccount.vatReceivable, calc.tax);
    _settleOut(p, d.payments, d.partyId);
    _weOwe(p, calc.total - p.paid, d.partyId);
    return p;
  }

  /// برگشت از فروش: کالا با همان بهای فروش اصلی به انبار برمی‌گردد.
  _Posting _saleReturn(SaleReturnDraft d) {
    final orig = d.originalId == null
        ? null
        : _original(d.originalId!, LedgerKind.sale, d.lines);
    final party = d.partyId ?? orig?['party_id'] as String?;
    final p = _invoiceStart(d, partyId: party)..refEventId = d.originalId;
    final calc = p.calc!;
    for (var i = 0; i < d.lines.length; i++) {
      final l = d.lines[i], c = calc.lines[i], item = _item(l.itemId);
      p.drS(SysAccount.salesReturns, c.net);
      if (item['kind'] == 'goods') {
        final cost = orig != null
            ? _originalCost(d.originalId!, l.itemId, l.qty.milli)
            : _unitCostFor(p, l.itemId, d.warehouseId, l.qty.milli);
        _put(p, l.itemId, d.warehouseId, l.qty.milli, cost);
        p.drS(SysAccount.inventory, cost);
        p.crS(SysAccount.cogs, cost);
      }
      p.lines.add(_line(l, c));
    }
    p.drS(SysAccount.vatPayable, calc.tax);
    _settleOut(p, d.payments, party);
    _customerOwes(p, -(calc.total - p.paid), party);
    return p;
  }

  /// برگشت از خرید: کالا به بهای میانگین از انبار خارج می‌شود؛ تفاوتش با
  /// مبلغ برگشتی به «تفاوت برگشت از خرید» می‌رود.
  _Posting _purchaseReturn(PurchaseReturnDraft d) {
    final orig = d.originalId == null
        ? null
        : _original(d.originalId!, LedgerKind.purchase, d.lines);
    final party = d.partyId ?? orig?['party_id'] as String?;
    final p = _invoiceStart(d, partyId: party)..refEventId = d.originalId;
    final calc = p.calc!;
    for (var i = 0; i < d.lines.length; i++) {
      final l = d.lines[i], c = calc.lines[i], item = _item(l.itemId);
      if (item['kind'] == 'goods') {
        final cost = _take(
          p,
          l.itemId,
          d.warehouseId,
          l.qty.milli,
          strict: true,
        );
        p.crS(SysAccount.inventory, cost);
        p.crS(SysAccount.purchaseReturnDiff, c.net - cost);
      } else {
        p.crS(SysAccount.boughtServices, c.net);
      }
      p.lines.add(_line(l, c));
    }
    p.crS(SysAccount.vatReceivable, calc.tax);
    _settleIn(p, d.payments, party);
    _weOwe(p, -(calc.total - p.paid), party);
    return p;
  }

  _Posting _invoiceStart(
    InvoiceDraft d, {
    bool allocateAdditions = false,
    String? partyId,
  }) {
    final party = partyId ?? d.partyId;
    if (d.lines.isEmpty) throw const LedgerException('دست‌کم یک سطر لازم است.');
    _warehouseName(d.warehouseId);
    if (party != null) _requireParty(party);
    final isReturn = d is SaleReturnDraft || d is PurchaseReturnDraft;
    if (isReturn && (d.additions != null || d.invoiceDiscount != null)) {
      throw const LedgerException(
        'در برگشتی، تخفیف و اضافات را روی قیمت سطرها اعمال کن.',
      );
    }
    final items = <Row>[];
    for (final l in d.lines) {
      final item = _item(l.itemId);
      if (item['archived'] == 1) {
        throw LedgerException('کالای «${item['name']}» بایگانی شده است.');
      }
      if (!l.qty.isPositive) {
        throw const LedgerException('مقدار هر سطر باید بیشتر از صفر باشد.');
      }
      if (l.unitPrice.isNegative) {
        throw const LedgerException('قیمت نمی‌تواند منفی باشد.');
      }
      items.add(item);
    }
    final vat = vatEnabled;
    final InvoiceCalc calc;
    try {
      calc = calcInvoice(
        lines: d.lines,
        taxable: [for (final i in items) vat && i['tax_exempt'] == 0],
        vatBp: vat ? vatRateBp : 0,
        invoiceDiscount: d.invoiceDiscount,
        additions: d.additions,
        allocTo: allocateAdditions
            ? [for (final i in items) i['kind'] == 'goods']
            : null,
      );
    } on InvoiceError catch (e) {
      throw LedgerException(e.message);
    }
    if (calc.total <= 0) throw const LedgerException('جمع فاکتور صفر است.');
    return _Posting(d.kind.name, d)
      ..partyId = party
      ..warehouseId = d.warehouseId
      ..calc = calc
      ..amount = calc.total
      ..gross = calc.gross
      ..discount = calc.discount
      ..tax = calc.tax
      ..additions = calc.additions;
  }

  _ELine _line(InvoiceLine l, LineCalc c) => _ELine(
    l.itemId,
    l.qty.milli,
    l.unitPrice.rialInt,
    discount: c.discount,
    tax: c.tax,
    net: c.net,
    expiresOn: l.expiresOn,
  );

  /// فاکتور اصلی برگشتی را بررسی می‌کند: نوعش درست باشد، برگشت نخورده باشد و
  /// مقدار برگشتی از مقدار باقیمانده بیشتر نباشد.
  Row _original(String id, LedgerKind kind, List<InvoiceLine> lines) {
    final r = db.select('SELECT * FROM events WHERE id = ?', [id]);
    if (r.isEmpty || r.first['kind'] != kind.name) {
      throw LedgerException('فاکتور ${kind.label} اصلی پیدا نشد.');
    }
    if (isReversed(id)) {
      throw const LedgerException('فاکتور اصلی قبلاً باطل شده است.');
    }
    final want = <String, int>{};
    for (final l in lines) {
      want[l.itemId] = (want[l.itemId] ?? 0) + l.qty.milli;
    }
    for (final e in want.entries) {
      final sold =
          db.select(
                'SELECT COALESCE(SUM(qty_milli),0) q FROM event_lines WHERE event_id = ? AND item_id = ?',
                [id, e.key],
              ).first['q']
              as int;
      final back =
          db
                  .select(
                    '''
        SELECT COALESCE(SUM(l.qty_milli),0) q FROM event_lines l JOIN events e ON e.id = l.event_id
        WHERE e.ref_event_id = ? AND l.item_id = ? AND e.reverses_id IS NULL
          AND NOT EXISTS (SELECT 1 FROM events x WHERE x.reverses_id = e.id)''',
                    [id, e.key],
                  )
                  .first['q']
              as int;
      if (e.value > sold - back) {
        throw LedgerException(
          'از «${_item(e.key)['name']}» فقط ${Qty.milli(sold - back).format()} '
          'قابل برگشت است.',
        );
      }
    }
    return r.first;
  }

  /// بهای کالایی که در فروش اصلی از انبار رفته بود، به نسبت مقدار برگشتی.
  int _originalCost(String eventId, String itemId, int qtyMilli) {
    final r = db.select(
      'SELECT COALESCE(SUM(-qty_milli),0) q, COALESCE(SUM(-value),0) v FROM stock_moves '
      'WHERE event_id = ? AND item_id = ?',
      [eventId, itemId],
    ).first;
    final q = r['q'] as int;
    if (q <= 0) return 0;
    return roundHalfUp(
      BigInt.from(r['v'] as int) * BigInt.from(qtyMilli),
      BigInt.from(q),
    );
  }

  /// بها برای ورود کالا وقتی منبع مشخصی نداریم: میانگین فعلی، یا آخرین خرید.
  int _unitCostFor(_Posting p, String itemId, String wh, int qtyMilli) {
    final (q, v) = _level(p, itemId, wh);
    if (q > 0) {
      return roundHalfUp(
        BigInt.from(v) * BigInt.from(qtyMilli),
        BigInt.from(q),
      );
    }
    return _lastCost(p, itemId, qtyMilli);
  }

  // ───────────── رویدادهای پولی ─────────────

  _Posting _service(ServiceDraft d) {
    _positive(d.amount);
    if (d.partyId != null) _requireParty(d.partyId!);
    final amount = d.amount.rialInt;
    final tax = vatEnabled
        ? roundHalfUp(
            BigInt.from(amount) * BigInt.from(vatRateBp),
            BigInt.from(10000),
          )
        : 0;
    final p = _Posting(d.kind.name, d)
      ..partyId = d.partyId
      ..amount = amount + tax
      ..gross = amount
      ..tax = tax;
    p.crS(SysAccount.serviceIncome, amount);
    p.crS(SysAccount.vatPayable, tax);
    _settleIn(p, d.payments, d.partyId);
    _customerOwes(p, p.amount - p.paid, d.partyId);
    return p;
  }

  _Posting _receive(ReceiveDraft d) {
    if (d.payments.isEmpty) {
      throw const LedgerException('مبلغ دریافتی را وارد کن.');
    }
    if (d.partyId != null) _requireParty(d.partyId!);
    final p = _Posting(d.kind.name, d)..partyId = d.partyId;
    _settleIn(p, d.payments, d.partyId);
    p.amount = p.paid;
    if (d.partyId != null) {
      p.crS(SysAccount.receivables, p.paid, party: d.partyId);
    } else {
      p.crS(SysAccount.otherIncome, p.paid);
    }
    return p;
  }

  _Posting _pay(PayDraft d) {
    if (d.payments.isEmpty) {
      throw const LedgerException('مبلغ پرداختی را وارد کن.');
    }
    _requireParty(d.partyId);
    final p = _Posting(d.kind.name, d)..partyId = d.partyId;
    _settleOut(p, d.payments, d.partyId);
    p.amount = p.paid;
    p.drS(SysAccount.payables, p.paid, party: d.partyId);
    return p;
  }

  _Posting _expense(ExpenseDraft d) {
    _positive(d.amount);
    final acc = _account(d.accountId);
    if (acc['type'] != 'expense' || _isGroup(d.accountId)) {
      throw const LedgerException('این حساب برای ثبت هزینه مناسب نیست.');
    }
    if (d.partyId != null) _requireParty(d.partyId!);
    final p = _Posting(d.kind.name, d)
      ..partyId = d.partyId
      ..amount = d.amount.rialInt;
    p.dr(d.accountId, p.amount);
    _settleOut(p, d.payments, d.partyId);
    _weOwe(p, p.amount - p.paid, d.partyId);
    return p;
  }

  _Posting _owner(OwnerDraft d) {
    _positive(d.amount);
    _requireMoneyAccount(d.accountId);
    final v = d.amount.rialInt;
    final p = _Posting(d.kind.name, d)
      ..amount = v
      ..paid = v;
    if (d.withdraw) {
      p.drS(SysAccount.drawings, v);
      p.cr(d.accountId, v);
    } else {
      p.dr(d.accountId, v);
      p.crS(SysAccount.ownerEquity, v);
    }
    return p;
  }

  // ───────────── انبار ─────────────

  _Posting _transfer(TransferDraft d) {
    if (d.fromWarehouseId == d.toWarehouseId) {
      throw const LedgerException('انبار مبدأ و مقصد یکی است.');
    }
    _warehouseName(d.fromWarehouseId);
    _warehouseName(d.toWarehouseId);
    if (d.lines.isEmpty) {
      throw const LedgerException('دست‌کم یک کالا لازم است.');
    }
    final p = _Posting(d.kind.name, d)..warehouseId = d.fromWarehouseId;
    for (final l in d.lines) {
      _requireGoods(l.itemId, l.qty);
      final cost = _take(
        p,
        l.itemId,
        d.fromWarehouseId,
        l.qty.milli,
        strict: true,
      );
      _put(p, l.itemId, d.toWarehouseId, l.qty.milli, cost);
      p.lines.add(_ELine(l.itemId, l.qty.milli, 0, net: cost));
      p.amount += cost;
    }
    return p;
  }

  _Posting _consume(ConsumeDraft d) {
    _warehouseName(d.warehouseId);
    if (d.lines.isEmpty) {
      throw const LedgerException('دست‌کم یک کالا لازم است.');
    }
    final p = _Posting(d.kind.name, d)..warehouseId = d.warehouseId;
    for (final l in d.lines) {
      _requireGoods(l.itemId, l.qty);
      final cost = _take(p, l.itemId, d.warehouseId, l.qty.milli, strict: true);
      p.lines.add(_ELine(l.itemId, l.qty.milli, 0, net: cost));
      p.amount += cost;
    }
    p.drS(SysAccount.wastage, p.amount);
    p.crS(SysAccount.inventory, p.amount);
    return p;
  }

  /// تولید: بهای مواد مصرفی عیناً بهای محصول می‌شود (حساب موجودی تغییری نمی‌کند).
  _Posting _produce(ProduceDraft d) {
    _warehouseName(d.warehouseId);
    if (d.inputs.isEmpty) throw const LedgerException('مواد مصرفی را مشخص کن.');
    _requireGoods(d.outputItemId, d.outputQty);
    final p = _Posting(d.kind.name, d)..warehouseId = d.warehouseId;
    for (final l in d.inputs) {
      _requireGoods(l.itemId, l.qty);
      if (l.itemId == d.outputItemId) {
        throw const LedgerException('محصول نمی‌تواند ماده اولیه خودش باشد.');
      }
      final cost = _take(
        p,
        l.itemId,
        d.warehouseId,
        l.qty.milli,
        strict: !d.allowNegativeStock,
      );
      p.lines.add(_ELine(l.itemId, l.qty.milli, 0, net: cost));
      p.amount += cost;
    }
    _put(p, d.outputItemId, d.warehouseId, d.outputQty.milli, p.amount);
    return p;
  }

  /// انبارگردانی: اختلاف شمارش با سیستم → کسری (هزینه) یا اضافات (درآمد).
  _Posting _count(StockCountDraft d) {
    _warehouseName(d.warehouseId);
    if (d.counts.isEmpty) throw const LedgerException('هیچ کالایی شمرده نشده.');
    final p = _Posting(d.kind.name, d)..warehouseId = d.warehouseId;
    for (final e in d.counts.entries) {
      final item = _item(e.key);
      if (item['kind'] != 'goods') {
        throw LedgerException('«${item['name']}» خدمت است و شمردن ندارد.');
      }
      if (e.value.isNegative) {
        throw const LedgerException('مقدار شمارش نمی‌تواند منفی باشد.');
      }
      final (sysQty, _) = _level(p, e.key, d.warehouseId);
      final diff = e.value.milli - sysQty;
      if (diff < 0) {
        final cost = _take(
          p,
          e.key,
          d.warehouseId,
          -diff,
          strict: false,
          silent: true,
        );
        p.drS(SysAccount.stockShortage, cost);
        p.crS(SysAccount.inventory, cost);
        p.lines.add(_ELine(e.key, -diff, 0, net: -cost));
        p.amount += cost;
      } else if (diff > 0) {
        final cost = _unitCostFor(p, e.key, d.warehouseId, diff);
        _put(p, e.key, d.warehouseId, diff, cost);
        p.drS(SysAccount.inventory, cost);
        p.crS(SysAccount.stockSurplus, cost);
        p.lines.add(_ELine(e.key, diff, 0, net: cost));
        p.amount += cost;
      }
    }
    return p;
  }

  // ───────────── اول دوره ─────────────

  _Posting _openingStock(OpeningStockDraft d) {
    _warehouseName(d.warehouseId);
    if (d.lines.isEmpty) {
      throw const LedgerException('دست‌کم یک کالا لازم است.');
    }
    final p = _Posting(d.kind.name, d)..warehouseId = d.warehouseId;
    for (final l in d.lines) {
      _requireGoods(l.itemId, l.qty);
      if (l.unitCost.isNegative) {
        throw const LedgerException('بها نمی‌تواند منفی باشد.');
      }
      final cost = roundHalfUp(
        BigInt.from(l.unitCost.rialInt) * BigInt.from(l.qty.milli),
        BigInt.from(1000),
      );
      _put(p, l.itemId, d.warehouseId, l.qty.milli, cost);
      p.lines.add(_ELine(l.itemId, l.qty.milli, l.unitCost.rialInt, net: cost));
      p.amount += cost;
    }
    p.drS(SysAccount.inventory, p.amount);
    p.crS(SysAccount.ownerEquity, p.amount);
    return p;
  }

  _Posting _openingMoney(OpeningMoneyDraft d) {
    _positive(d.amount);
    _requireMoneyAccount(d.accountId);
    final p = _Posting(d.kind.name, d)..amount = d.amount.rialInt;
    p.dr(d.accountId, p.amount);
    p.crS(SysAccount.ownerEquity, p.amount);
    return p;
  }

  _Posting _openingParty(OpeningPartyDraft d) {
    _requireParty(d.partyId);
    final v = d.balance.rialInt;
    if (v == 0) throw const LedgerException('مانده صفر است.');
    final p = _Posting(d.kind.name, d)
      ..partyId = d.partyId
      ..amount = v.abs();
    if (v > 0) {
      p.drS(SysAccount.receivables, v, party: d.partyId);
    } else {
      p.crS(SysAccount.payables, -v, party: d.partyId);
    }
    p.crS(SysAccount.ownerEquity, v);
    return p;
  }

  // ───────────── چک ─────────────

  /// چرخه چک دریافتی: در دست → خوابانده به بانک → وصول | برگشت؛ یا خرج (به
  /// فروشنده) یا استرداد. چرخه چک پرداختی: صادره → پاس | برگشت.
  _Posting _chequeAction(ChequeActionDraft d) {
    final c = _cheque(d.chequeId);
    final status = c['status'] as String;
    final party = c['party_id'] as String;
    final amount = c['amount'] as int;
    final cid = d.chequeId;
    final p = _Posting(d.kind.name, d)
      ..chequeId = cid
      ..partyId = party
      ..amount = amount;
    void change(String to, {String? bankAccount, String? holder}) =>
        p.chequeChanges[cid] = _ChequeChange(
          status,
          to,
          holderFrom: c['holder_id'] as String?,
          holderTo: holder,
          bankAccountId: bankAccount,
        );
    Never bad() => throw LedgerException(
      'چک با وضعیت «${chequeStatusLabel(status)}» را نمی‌شود '
      '«${d.kind.label}» کرد.',
    );

    if (c['direction'] == 'in') {
      switch ((d.action, status)) {
        case (ChequeAction.deposit, 'inHand'):
          final acc = d.accountId ?? SysAccount.bank.id;
          _requireMoneyAccount(acc, bankOnly: true);
          p.drS(
            SysAccount.chequesInCollection,
            amount,
            party: party,
            cheque: cid,
          );
          p.crS(SysAccount.notesReceivable, amount, party: party, cheque: cid);
          change('deposited', bankAccount: acc);
        case (ChequeAction.clear, 'deposited'):
          final acc =
              d.accountId ??
              (c['bank_account_id'] as String?) ??
              SysAccount.bank.id;
          _requireMoneyAccount(acc);
          p.dr(acc, amount);
          p.crS(
            SysAccount.chequesInCollection,
            amount,
            party: party,
            cheque: cid,
          );
          change('cleared');
        case (ChequeAction.clear, 'inHand'): // نقد کردن چک در بانک صادرکننده
          final acc = d.accountId ?? SysAccount.cash.id;
          _requireMoneyAccount(acc);
          p.dr(acc, amount);
          p.crS(SysAccount.notesReceivable, amount, party: party, cheque: cid);
          change('cleared');
        case (ChequeAction.bounce, 'deposited'):
          p.drS(SysAccount.receivables, amount, party: party);
          p.crS(
            SysAccount.chequesInCollection,
            amount,
            party: party,
            cheque: cid,
          );
          change('bounced');
        case (ChequeAction.bounce, 'inHand'):
          p.drS(SysAccount.receivables, amount, party: party);
          p.crS(SysAccount.notesReceivable, amount, party: party, cheque: cid);
          change('bounced');
        case (ChequeAction.bounce, 'endorsed'): // فروشنده چک برگشتی را پس آورد
          final holder = c['holder_id'] as String;
          p.drS(SysAccount.receivables, amount, party: party);
          p.crS(SysAccount.payables, amount, party: holder);
          change('bounced');
        case (ChequeAction.giveBack, 'inHand'):
          p.drS(SysAccount.receivables, amount, party: party);
          p.crS(SysAccount.notesReceivable, amount, party: party, cheque: cid);
          change('returned');
        default:
          bad();
      }
    } else {
      final acc =
          d.accountId ??
          (c['bank_account_id'] as String?) ??
          SysAccount.bank.id;
      switch ((d.action, status)) {
        case (ChequeAction.clear, 'issued'):
          _requireMoneyAccount(acc, bankOnly: true);
          p.drS(SysAccount.notesPayable, amount, party: party, cheque: cid);
          p.cr(acc, amount);
          change('cleared');
        case (ChequeAction.bounce, 'issued'):
          p.drS(SysAccount.notesPayable, amount, party: party, cheque: cid);
          p.crS(SysAccount.payables, amount, party: party);
          change('bounced');
        default:
          bad();
      }
    }
    return p;
  }

  Row _cheque(String id) {
    final r = db.select('SELECT * FROM cheques WHERE id = ?', [id]);
    if (r.isEmpty) throw const LedgerException('چک پیدا نشد.');
    return r.first;
  }

  // ───────────── سند دستی ─────────────

  static const _noManual = {
    SysAccount.inventory,
    SysAccount.notesReceivable,
    SysAccount.notesPayable, //
    SysAccount.chequesInCollection,
  };

  _Posting _journal(JournalDraft d) {
    if (d.lines.length < 2) {
      throw const LedgerException('سند دست‌کم دو سطر دارد.');
    }
    final p = _Posting(d.kind.name, d);
    for (final l in d.lines) {
      _account(l.accountId);
      if (_isGroup(l.accountId)) {
        throw const LedgerException(
          'روی حساب گروه نمی‌شود سند زد؛ حساب معین را انتخاب کن.',
        );
      }
      if (_noManual.any((a) => a.id == l.accountId)) {
        throw LedgerException(
          'حساب «${_accountName(l.accountId)}» فقط با رویداد خودش تغییر می‌کند '
          '(انبار با خرید/فروش/انبارگردانی، چک با عملیات چک).',
        );
      }
      if (l.partyId != null) _requireParty(l.partyId!);
      final dr = l.debit?.rialInt ?? 0, cr = l.credit?.rialInt ?? 0;
      if (dr < 0 || cr < 0 || (dr == 0) == (cr == 0)) {
        throw const LedgerException(
          'هر سطر سند یا بدهکار است یا بستانکار، با مبلغ مثبت.',
        );
      }
      p.journal.add(
        _JLine(l.accountId, l.partyId, debit: dr, credit: cr, memo: l.memo),
      );
      p.amount += dr;
    }
    final cr = p.journal.fold(0, (s, j) => s + j.credit);
    if (cr != p.amount) {
      throw LedgerException(
        'سند تراز نیست: بدهکار ${Money.fromRial(p.amount).format(unit: MoneyUnit.rial)} '
        '، بستانکار ${Money.fromRial(cr).format(unit: MoneyUnit.rial)}',
      );
    }
    return p;
  }

  // ───────────── برگشت (ابطال) ─────────────

  _Posting _buildReverse(String eventId, String? note) {
    final rows = db.select('SELECT * FROM events WHERE id = ?', [eventId]);
    if (rows.isEmpty) throw const LedgerException('این رویداد پیدا نشد.');
    final e = rows.first;
    if (e['reverses_id'] != null) {
      throw const LedgerException(
        'برگشتِ یک برگشت ممکن نیست؛ رویداد را دوباره ثبت کن.',
      );
    }
    if (isReversed(eventId)) {
      throw const LedgerException('این رویداد قبلاً برگشت خورده.');
    }
    final returns = db.select(
      '''SELECT 1 FROM events r WHERE r.ref_event_id = ?
        AND NOT EXISTS (SELECT 1 FROM events x WHERE x.reverses_id = r.id)''',
      [eventId],
    );
    if (returns.isNotEmpty) {
      throw const LedgerException(
        'برای این فاکتور برگشتی ثبت شده؛ اول آن را باطل کن.',
      );
    }

    final p = _Posting(e['kind'] as String)
      ..partyId = e['party_id'] as String?
      ..warehouseId = e['warehouse_id'] as String?
      ..amount = e['amount'] as int
      ..paid = e['paid'] as int
      ..gross = e['gross'] as int
      ..discount = e['discount'] as int
      ..tax = e['tax'] as int
      ..additions = e['additions'] as int
      ..chequeId = e['cheque_id'] as String?
      ..note = note
      ..reversesId = eventId;

    for (final j in db.select(
      'SELECT * FROM journal_lines WHERE event_id = ?',
      [eventId],
    )) {
      p.journal.add(
        _JLine(
          j['account_id'] as String,
          j['party_id'] as String?,
          debit: j['credit'] as int,
          credit: j['debit'] as int,
          cheque: j['cheque_id'] as String?,
        ),
      );
    }
    for (final m in db.select('SELECT * FROM stock_moves WHERE event_id = ?', [
      eventId,
    ])) {
      final item = m['item_id'] as String, wh = m['warehouse_id'] as String;
      final q = -(m['qty_milli'] as int);
      final (cur, _) = _level(p, item, wh);
      if (cur + q < 0) {
        p.warnings.add(
          'با این برگشت، موجودی «${_item(item)['name']}» منفی می‌شود.',
        );
      }
      _addMove(p, item, wh, q, -(m['value'] as int));
    }

    // وضعیت چک‌ها به قبل برمی‌گردد — فقط اگر بعدش عملیات دیگری روی چک نشده باشد.
    final meta = e['meta'] == null
        ? null
        : jsonDecode(e['meta'] as String) as Map<String, dynamic>;
    final changes = (meta?['cheques'] as Map<String, dynamic>?) ?? {};
    for (final ch in changes.entries) {
      final v = ch.value as Map<String, dynamic>;
      final now = _cheque(ch.key)['status'] as String;
      if (now != v['to']) {
        throw LedgerException(
          'روی این چک بعداً عملیات «${chequeStatusLabel(now)}» ثبت شده؛ اول آن را برگردان.',
        );
      }
      p.chequeChanges[ch.key] = _ChequeChange(
        now,
        (v['from'] as String?) ?? 'void',
        holderFrom: v['holderTo'] as String?,
        holderTo: v['holderFrom'] as String?,
      );
    }
    return p;
  }

  // ───────────── تسویه ─────────────

  /// پول یا چک به ما می‌رسد (فروش، دریافت، برگشت از خرید).
  void _settleIn(_Posting p, List<Settlement> list, String? partyId) {
    for (final s in list) {
      _positive(s.amount);
      final v = s.amount.rialInt;
      switch (s) {
        case MoneySettlement():
          _requireMoneyAccount(s.accountId);
          p.dr(s.accountId, v);
        case NewCheque():
          if (partyId == null) {
            throw const LedgerException('برای چک، طرف حساب را مشخص کن.');
          }
          final id = Ledger._uuid();
          p.newCheques.add(
            _NewCheque(
              id,
              'in',
              _chqNo(s.number),
              s.bank.trim(),
              s.dueDate,
              v,
              partyId,
              'inHand',
              null,
            ),
          );
          p.chequeChanges[id] = _ChequeChange(null, 'inHand');
          p.drS(SysAccount.notesReceivable, v, party: partyId, cheque: id);
        case EndorseCheque():
          throw const LedgerException(
            'چک دیگران را فقط می‌شود برای پرداخت خرج کرد.',
          );
      }
      p.paid += v;
    }
  }

  /// پول یا چک از ما می‌رود (خرید، پرداخت، هزینه، برگشت از فروش).
  void _settleOut(_Posting p, List<Settlement> list, String? partyId) {
    for (final s in list) {
      _positive(s.amount);
      final v = s.amount.rialInt;
      switch (s) {
        case MoneySettlement():
          _requireMoneyAccount(s.accountId);
          p.cr(s.accountId, v);
        case NewCheque():
          if (partyId == null) {
            throw const LedgerException('برای چک، طرف حساب را مشخص کن.');
          }
          final acc = s.bankAccountId ?? SysAccount.bank.id;
          _requireMoneyAccount(acc, bankOnly: true);
          final id = Ledger._uuid();
          p.newCheques.add(
            _NewCheque(
              id,
              'out',
              _chqNo(s.number),
              s.bank.trim(),
              s.dueDate,
              v,
              partyId,
              'issued',
              acc,
            ),
          );
          p.chequeChanges[id] = _ChequeChange(null, 'issued');
          p.crS(SysAccount.notesPayable, v, party: partyId, cheque: id);
        case EndorseCheque():
          if (partyId == null) {
            throw const LedgerException(
              'چک را به چه کسی می‌دهی؟ طرف حساب را مشخص کن.',
            );
          }
          final c = _cheque(s.chequeId);
          final status =
              p.chequeChanges[s.chequeId]?.to ?? c['status'] as String;
          if (c['direction'] != 'in' || status != 'inHand') {
            throw const LedgerException(
              'فقط چکی را که در دست داری می‌شود خرج کرد.',
            );
          }
          if (c['amount'] != v) {
            throw const LedgerException('مبلغ با مبلغ خود چک یکی نیست.');
          }
          p.crS(
            SysAccount.notesReceivable,
            v,
            party: c['party_id'] as String,
            cheque: s.chequeId,
          );
          p.chequeChanges[s.chequeId] = _ChequeChange(
            status,
            'endorsed',
            holderTo: partyId,
          );
      }
      p.paid += v;
    }
  }

  static String _chqNo(String n) {
    final t = n.trim();
    if (t.isEmpty) throw const LedgerException('شماره چک را وارد کن.');
    return t;
  }

  /// باقی‌مانده فاکتور فروش به حساب مشتری (منفی = بیشتر پرداخت کرده، بستانکار می‌شود).
  void _customerOwes(_Posting p, int rest, String? partyId) {
    if (rest == 0) return;
    if (partyId == null) {
      throw LedgerException(
        rest > 0 ? 'همه مبلغ دریافت نشده؛ برای ثبت نسیه، مشتری را مشخص کن.' : 'مبلغ دریافتی از جمع بیشتر است؛ یا مبلغ را درست کن یا مشتری را مشخص کن تا بستانکار شود.',
      );
    }
    p.drS(SysAccount.receivables, rest, party: partyId);
    if (rest > 0) _creditLimitWarning(p, partyId, rest);
  }

  /// باقی‌مانده خرید/هزینه که به طرف بدهکار می‌شویم (منفی = پیش‌پرداخت).
  void _weOwe(_Posting p, int rest, String? partyId) {
    if (rest == 0) return;
    if (partyId == null) {
      throw LedgerException(
        rest > 0 ? 'همه مبلغ پرداخت نشده؛ برای ثبت نسیه، فروشنده را مشخص کن.' : 'مبلغ پرداختی از جمع بیشتر است؛ یا مبلغ را درست کن یا فروشنده را مشخص کن.',
      );
    }
    p.crS(SysAccount.payables, rest, party: partyId);
  }

  void _creditLimitWarning(_Posting p, String partyId, int added) {
    final limit = db.select(
      'SELECT credit_limit, name FROM parties WHERE id = ?',
      [partyId],
    ).first;
    if (limit['credit_limit'] == null) return;
    final after = partyBalance(partyId).rialInt + added;
    if (after > (limit['credit_limit'] as int)) {
      p.warnings.add('بدهی «${limit['name']}» از سقف اعتبارش بیشتر می‌شود.');
    }
  }

  // ───────────── موجودی در حال ثبت ─────────────

  (int, int) _level(_Posting p, String item, String wh) {
    final k = '$item|$wh';
    return p.running[k] ??= () {
      final r = db.select(
        'SELECT qty_milli, value FROM stock_balances WHERE item_id = ? AND warehouse_id = ?',
        [item, wh],
      );
      return r.isEmpty
          ? (0, 0)
          : (r.first['qty_milli'] as int, r.first['value'] as int);
    }();
  }

  void _addMove(_Posting p, String item, String wh, int qty, int value) {
    final (q, v) = _level(p, item, wh);
    p.running['$item|$wh'] = (q + qty, v + value);
    p.moves.add(_Move(item, wh, qty, value));
  }

  void _put(_Posting p, String item, String wh, int qty, int value) =>
      _addMove(p, item, wh, qty, value);

  /// خروج کالا به بهای میانگین موزون. برمی‌گرداند: بهای خروج به ریال.
  /// آخرین واحد همه ارزش باقی‌مانده را می‌برد تا گرد کردن روی هم جمع نشود.
  int _take(
    _Posting p,
    String item,
    String wh,
    int qty, {
    required bool strict,
    bool silent = false,
  }) {
    final (q, v) = _level(p, item, wh);
    if (qty > q && !silent) {
      final msg =
          'موجودی «${_item(item)['name']}» در ${_warehouseName(wh)} کافی نیست '
          '(موجود: ${Qty.milli(q).format()}).';
      if (strict) throw LedgerException(msg);
      p.warnings.add(msg);
    }
    final int cost;
    if (q > 0 && qty <= q) {
      cost = qty == q
          ? v
          : roundHalfUp(BigInt.from(v) * BigInt.from(qty), BigInt.from(q));
    } else if (q > 0) {
      cost = v + _lastCost(p, item, qty - q); // بخش موجود + کسری به آخرین بها
    } else {
      cost = _lastCost(p, item, qty);
    }
    _addMove(p, item, wh, -qty, -cost);
    return cost;
  }

  /// بهای [qty] به آخرین قیمت خرید (یا قیمت خرید تعریف‌شده کالا).
  int _lastCost(_Posting p, String item, int qty) {
    final last = db.select(
      'SELECT value, qty_milli FROM stock_moves WHERE item_id = ? AND qty_milli > 0 AND value > 0 '
      'ORDER BY occurred_at DESC, rowid DESC LIMIT 1',
      [item],
    );
    if (last.isNotEmpty) {
      return roundHalfUp(
        BigInt.from(last.first['value'] as int) * BigInt.from(qty),
        BigInt.from(last.first['qty_milli'] as int),
      );
    }
    final price = _item(item)['purchase_price'] as int?;
    if (price != null) {
      return roundHalfUp(
        BigInt.from(price) * BigInt.from(qty),
        BigInt.from(1000),
      );
    }
    p.warnings.add(
      'بهای خرید «${_item(item)['name']}» معلوم نیست؛ با بهای صفر حساب شد.',
    );
    return 0;
  }

  // ───────────── اعتبارسنجی ─────────────

  void _positive(Money m) {
    if (m.isNegative || m.isZero) {
      throw const LedgerException('مبلغ باید بیشتر از صفر باشد.');
    }
    m.rialInt; // کسر ریال → خطا
  }

  void _requireGoods(String itemId, Qty qty) {
    final item = _item(itemId);
    if (item['kind'] != 'goods') {
      throw LedgerException('«${item['name']}» خدمت است و موجودی ندارد.');
    }
    if (!qty.isPositive) {
      throw const LedgerException('مقدار باید بیشتر از صفر باشد.');
    }
  }

  void _requireMoneyAccount(String id, {bool bankOnly = false}) {
    final a = _account(id);
    final kind = a['money_kind'] as String?;
    if (kind == null) {
      throw const LedgerException('این حساب صندوق یا بانک نیست.');
    }
    if (bankOnly && kind != 'bank') {
      throw const LedgerException('این کار فقط با حساب بانکی ممکن است.');
    }
    if (a['archived'] == 1) {
      throw const LedgerException('این صندوق/بانک بایگانی شده است.');
    }
  }

  bool _isGroup(String accountId) =>
      SysAccount.values.any((a) => a.isGroup && a.id == accountId);
}

String chequeStatusLabel(String s) => switch (s) {
  'inHand' => 'در دست',
  'deposited' => 'خوابانده‌شده به حساب',
  'cleared' => 'وصول/پاس‌شده',
  'bounced' => 'برگشتی',
  'endorsed' => 'خرج‌شده',
  'returned' => 'مسترد',
  'issued' => 'صادره',
  'void' => 'باطل',
  _ => s,
};
