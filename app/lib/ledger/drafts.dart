/// پیش‌نویس رویدادها — زبان مشترک کاربر، دستیار هوشمند و OCR با موتور.
///
/// پیش‌نویس فقط «پیشنهاد» است و هیچ اثری ندارد. مسیر همیشه این است:
///   پیش‌نویس → [Ledger.preview] (نمایش اثرها به کاربر) → تأیید → [Ledger.post]
/// همه پیش‌نویس‌ها به JSON تبدیل می‌شوند (draft_json.dart) تا دستیار هوشمند
/// بسازدشان و پیش‌فاکتورها ذخیره شوند.
library;

import '../core/money.dart';
import '../core/quantity.dart';
import 'chart.dart';

/// نوع رویداد در دفتر. اسم‌ها در دیتابیس ذخیره می‌شوند؛ تغییرشان نده.
enum LedgerKind {
  sale('فروش'),
  purchase('خرید'),
  saleReturn('برگشت از فروش'),
  purchaseReturn('برگشت از خرید'),
  service('خدمت'),
  receive('دریافت'),
  pay('پرداخت'),
  expense('هزینه'),
  transfer('انتقال بین انبارها'),
  consume('ضایعات / مصرف'),
  produce('تولید'),
  stockCount('انبارگردانی'),
  openingStock('موجودی اول دوره کالا'),
  openingMoney('موجودی اول دوره صندوق/بانک'),
  openingParty('مانده اول دوره طرف حساب'),
  ownerIn('آورده صاحب کار'),
  ownerOut('برداشت صاحب کار'),
  chequeDeposit('خواباندن چک به حساب'),
  chequeClear('وصول/پاس شدن چک'),
  chequeBounce('برگشت خوردن چک'),
  chequeReturn('استرداد چک'),
  journal('سند دستی');

  const LedgerKind(this.label);
  final String label;
}

/// ورودی از کجا آمده — برای ردیابی (اصل ۲).
enum DraftSource { user, ai, ocr }

// ───────────── تخفیف و تسویه ─────────────

/// تخفیف: درصدی (به ده‌هزارم؛ ۵٪ = 500) یا مبلغی.
class Discount {
  const Discount.percentBp(int this.bp) : amount = null;
  const Discount.amount(Money this.amount) : bp = null;
  factory Discount.percent(int percent) => Discount.percentBp(percent * 100);

  final int? bp;
  final Money? amount;
}

/// یک روش پرداخت/دریافت در فاکتور یا رسید. یک فاکتور می‌تواند ترکیبی
/// تسویه شود: مثلاً بخشی نقد، بخشی کارت، بخشی چک.
sealed class Settlement {
  const Settlement();
  Money get amount;

  /// نقد، به صندوق پیش‌فرض یا صندوق مشخص.
  const factory Settlement.cash(Money amount, {String? accountId}) =
      MoneySettlement._cash;

  /// کارت یا واریز، به بانک پیش‌فرض یا حساب بانکی مشخص.
  const factory Settlement.bank(Money amount, {String? accountId}) =
      MoneySettlement._bank;
}

class MoneySettlement extends Settlement {
  const MoneySettlement(this.accountId, this.amount);
  const MoneySettlement._cash(this.amount, {String? accountId})
    : accountId = accountId ?? _cashId;
  const MoneySettlement._bank(this.amount, {String? accountId})
    : accountId = accountId ?? _bankId;

  static const _cashId = 'sys:cash';
  static const _bankId = 'sys:bank';

  /// حساب صندوق یا بانک (زیرمجموعه صندوق/بانک در طرح حساب).
  final String accountId;
  @override
  final Money amount;
}

/// چک تازه: در فروش/دریافت یعنی چک گرفتم؛ در خرید/پرداخت یعنی چک دادم.
class NewCheque extends Settlement {
  const NewCheque({
    required this.number,
    required this.bank,
    required this.dueDate,
    required this.amount,
    this.bankAccountId,
  });
  final String number;
  final String bank;
  final DateTime dueDate;
  @override
  final Money amount;

  /// برای چکی که خودمان می‌دهیم: از کدام حساب بانکی.
  final String? bankAccountId;
}

/// خرج کردن چکی که از مشتری گرفته‌ایم (دادنش به فروشنده).
class EndorseCheque extends Settlement {
  const EndorseCheque({required this.chequeId, required this.amount});
  final String chequeId;

  /// باید با مبلغ خود چک برابر باشد؛ موتور بررسی می‌کند.
  @override
  final Money amount;
}

// ───────────── سطرها ─────────────

class InvoiceLine {
  const InvoiceLine({
    required this.itemId,
    required this.qty,
    required this.unitPrice,
    this.discount,
    this.expiresOn,
  });
  final String itemId;
  final Qty qty;
  final Money unitPrice;
  final Discount? discount;

  /// فقط برای خرید کالای تاریخ‌دار.
  final DateTime? expiresOn;
}

class StockLine {
  const StockLine(this.itemId, this.qty);
  final String itemId;
  final Qty qty;
}

class CostLine {
  const CostLine({
    required this.itemId,
    required this.qty,
    required this.unitCost,
  });
  final String itemId;
  final Qty qty;
  final Money unitCost;
}

class JournalDraftLine {
  const JournalDraftLine({
    required this.accountId,
    this.partyId,
    this.debit,
    this.credit,
    this.memo,
  });
  final String accountId;
  final String? partyId;
  final Money? debit;
  final Money? credit;
  final String? memo;
}

// ───────────── پیش‌نویس‌ها ─────────────

sealed class EventDraft {
  const EventDraft({
    this.note,
    this.occurredAt,
    this.source = DraftSource.user,
  });
  final String? note;

  /// خالی = زمان ثبت.
  final DateTime? occurredAt;
  final DraftSource source;

  LedgerKind get kind;
}

/// پایه فاکتورهای کالا/خدمت (فروش، خرید و برگشتی‌ها).
sealed class InvoiceDraft extends EventDraft {
  const InvoiceDraft({
    required this.lines,
    this.payments = const [],
    this.partyId,
    this.warehouseId = mainWarehouseId,
    this.invoiceDiscount,
    this.additions,
    super.note,
    super.occurredAt,
    super.source,
  });
  final List<InvoiceLine> lines;
  final List<Settlement> payments;
  final String? partyId;
  final String warehouseId;

  /// تخفیف کل فاکتور؛ به نسبت مبلغ بین سطرها پخش می‌شود.
  final Discount? invoiceDiscount;

  /// اضافات (کرایه حمل و ...). در خرید روی بهای کالا سرشکن می‌شود.
  final Money? additions;

  Money get paid => payments.fold(Money.zero, (s, p) => s + p.amount);
}

/// «فروختم»
class SaleDraft extends InvoiceDraft {
  const SaleDraft({
    required super.lines,
    super.payments,
    super.partyId,
    super.warehouseId,
    super.invoiceDiscount,
    super.additions,
    this.allowNegativeStock = false,
    super.note,
    super.occurredAt,
    super.source,
  });

  /// کاربر هشدار «موجودی کافی نیست» را دیده و تأیید کرده.
  final bool allowNegativeStock;

  @override
  LedgerKind get kind => LedgerKind.sale;
}

/// «خریدم»
class PurchaseDraft extends InvoiceDraft {
  const PurchaseDraft({
    required super.lines,
    super.payments,
    super.partyId,
    super.warehouseId,
    super.invoiceDiscount,
    super.additions,
    super.note,
    super.occurredAt,
    super.source,
  });
  @override
  LedgerKind get kind => LedgerKind.purchase;
}

/// مشتری جنس را پس آورد. [originalId] = فاکتور فروش اصلی (اختیاری ولی بهتر).
class SaleReturnDraft extends InvoiceDraft {
  const SaleReturnDraft({
    required super.lines,
    super.payments,
    super.partyId,
    super.warehouseId,
    this.originalId,
    super.note,
    super.occurredAt,
    super.source,
  });
  final String? originalId;
  @override
  LedgerKind get kind => LedgerKind.saleReturn;
}

/// جنس را به فروشنده پس دادم.
class PurchaseReturnDraft extends InvoiceDraft {
  const PurchaseReturnDraft({
    required super.lines,
    super.payments,
    super.partyId,
    super.warehouseId,
    this.originalId,
    super.note,
    super.occurredAt,
    super.source,
  });
  final String? originalId;
  @override
  LedgerKind get kind => LedgerKind.purchaseReturn;
}

/// «کار انجام دادم» — مبلغ قبل از مالیات.
class ServiceDraft extends EventDraft {
  const ServiceDraft({
    required this.amount,
    this.payments = const [],
    this.partyId,
    super.note,
    super.occurredAt,
    super.source,
  });
  final Money amount;
  final List<Settlement> payments;
  final String? partyId;
  @override
  LedgerKind get kind => LedgerKind.service;
}

/// «پول گرفتم» — با طرف حساب: تسویه طلب. بدون طرف حساب: سایر درآمد.
class ReceiveDraft extends EventDraft {
  const ReceiveDraft({
    required this.payments,
    this.partyId,
    super.note,
    super.occurredAt,
    super.source,
  });
  final List<Settlement> payments;
  final String? partyId;
  Money get amount => payments.fold(Money.zero, (s, p) => s + p.amount);
  @override
  LedgerKind get kind => LedgerKind.receive;
}

/// «پول دادم» — به یک طرف حساب.
class PayDraft extends EventDraft {
  const PayDraft({
    required this.payments,
    required this.partyId,
    super.note,
    super.occurredAt,
    super.source,
  });
  final List<Settlement> payments;
  final String partyId;
  Money get amount => payments.fold(Money.zero, (s, p) => s + p.amount);
  @override
  LedgerKind get kind => LedgerKind.pay;
}

/// «خرج کردم». [accountId] یک حساب هزینه است (آماده یا ساخت کاربر).
/// اگر همه‌اش پرداخت نشده، باقی بدهی به [partyId] است (مثل قبض نپرداخته).
class ExpenseDraft extends EventDraft {
  ExpenseDraft({
    required this.amount,
    ExpenseCategory category = ExpenseCategory.other,
    String? accountId,
    List<Settlement>? payments,
    this.partyId,
    super.note,
    super.occurredAt,
    super.source,
  }) : accountId = accountId ?? category.account.id,
       payments = payments ?? [Settlement.cash(amount)];
  final Money amount;
  final String accountId;
  final List<Settlement> payments;
  final String? partyId;
  @override
  LedgerKind get kind => LedgerKind.expense;
}

/// جابه‌جایی کالا بین انبارها/شعبه‌ها. اثر حسابداری ندارد.
class TransferDraft extends EventDraft {
  const TransferDraft({
    required this.fromWarehouseId,
    required this.toWarehouseId,
    required this.lines,
    super.note,
    super.occurredAt,
    super.source,
  });
  final String fromWarehouseId;
  final String toWarehouseId;
  final List<StockLine> lines;
  @override
  LedgerKind get kind => LedgerKind.transfer;
}

/// ضایعات، خرابی یا مصرف داخلی.
class ConsumeDraft extends EventDraft {
  const ConsumeDraft({
    required this.lines,
    this.warehouseId = mainWarehouseId,
    super.note,
    super.occurredAt,
    super.source,
  });
  final List<StockLine> lines;
  final String warehouseId;
  @override
  LedgerKind get kind => LedgerKind.consume;
}

/// «تولید کردم»: مواد مصرف می‌شود، محصول با همان بها وارد انبار می‌شود.
class ProduceDraft extends EventDraft {
  const ProduceDraft({
    required this.inputs,
    required this.outputItemId,
    required this.outputQty,
    this.warehouseId = mainWarehouseId,
    this.allowNegativeStock = false,
    super.note,
    super.occurredAt,
    super.source,
  });
  final List<StockLine> inputs;
  final String outputItemId;
  final Qty outputQty;
  final String warehouseId;
  final bool allowNegativeStock;
  @override
  LedgerKind get kind => LedgerKind.produce;
}

/// انبارگردانی: مقدار شمرده‌شده هر کالا. موتور مغایرت را خودش حساب می‌کند.
class StockCountDraft extends EventDraft {
  const StockCountDraft({
    required this.counts,
    this.warehouseId = mainWarehouseId,
    super.note,
    super.occurredAt,
    super.source,
  });
  final Map<String, Qty> counts;
  final String warehouseId;
  @override
  LedgerKind get kind => LedgerKind.stockCount;
}

/// کالایی که از قبل داری (هنگام شروع کار با برنامه).
class OpeningStockDraft extends EventDraft {
  const OpeningStockDraft({
    required this.lines,
    this.warehouseId = mainWarehouseId,
    super.note,
    super.occurredAt,
    super.source,
  });
  final List<CostLine> lines;
  final String warehouseId;
  @override
  LedgerKind get kind => LedgerKind.openingStock;
}

/// پولی که از قبل در صندوق یا بانک داری.
class OpeningMoneyDraft extends EventDraft {
  const OpeningMoneyDraft({
    required this.accountId,
    required this.amount,
    super.note,
    super.occurredAt,
    super.source,
  });
  final String accountId;
  final Money amount;
  @override
  LedgerKind get kind => LedgerKind.openingMoney;
}

/// طلب/بدهی قبلی با یک طرف حساب. مثبت = او به ما بدهکار است.
class OpeningPartyDraft extends EventDraft {
  const OpeningPartyDraft({
    required this.partyId,
    required this.balance,
    super.note,
    super.occurredAt,
    super.source,
  });
  final String partyId;
  final Money balance;
  @override
  LedgerKind get kind => LedgerKind.openingParty;
}

/// صاحب کار پول آورد ([withdraw] = false) یا برداشت.
class OwnerDraft extends EventDraft {
  const OwnerDraft({
    required this.amount,
    required this.withdraw,
    this.accountId = 'sys:cash',
    super.note,
    super.occurredAt,
    super.source,
  });
  final Money amount;
  final bool withdraw;
  final String accountId;
  @override
  LedgerKind get kind => withdraw ? LedgerKind.ownerOut : LedgerKind.ownerIn;
}

enum ChequeAction {
  /// چک دریافتی را به بانک دادم.
  deposit(LedgerKind.chequeDeposit),

  /// وصول شد (دریافتی) یا پاس شد (پرداختی).
  clear(LedgerKind.chequeClear),

  /// برگشت خورد.
  bounce(LedgerKind.chequeBounce),

  /// چک دریافتی را به صاحبش پس دادم.
  giveBack(LedgerKind.chequeReturn);

  const ChequeAction(this.kind);
  final LedgerKind kind;
}

class ChequeActionDraft extends EventDraft {
  const ChequeActionDraft({
    required this.chequeId,
    required this.action,
    this.accountId,
    super.note,
    super.occurredAt,
    super.source,
  });
  final String chequeId;
  final ChequeAction action;

  /// حساب بانکی برای خواباندن/وصول، یا صندوق برای نقد کردن چک.
  final String? accountId;
  @override
  LedgerKind get kind => action.kind;
}

/// سند دستی — فقط حالت حسابدار.
class JournalDraft extends EventDraft {
  const JournalDraft({
    required this.lines,
    super.note,
    super.occurredAt,
    super.source,
  });
  final List<JournalDraftLine> lines;
  @override
  LedgerKind get kind => LedgerKind.journal;
}
