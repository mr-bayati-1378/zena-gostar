/// محاسبه فاکتور: جمع سطر، تخفیف سطر، تخفیف کل، مالیات، اضافات.
///
/// تابع خالص است (بدون دیتابیس) تا در پیش‌نمایش و تست به‌کار برود.
/// قاعده گرد کردن: همه چیز به ریال صحیح، نیم به بالا. تخفیف کل و اضافات با
/// روش «بزرگ‌ترین باقیمانده» بین سطرها پخش می‌شوند تا جمع دقیقاً برابر بماند.
library;

import '../core/money.dart';
import 'drafts.dart';

class LineCalc {
  const LineCalc({
    required this.gross,
    required this.lineDiscount,
    required this.invoiceDiscount,
    required this.tax,
    required this.addition,
  });

  /// مقدار × قیمت واحد.
  final int gross;
  final int lineDiscount;

  /// سهم این سطر از تخفیف کل فاکتور.
  final int invoiceDiscount;
  final int tax;

  /// سهم این سطر از اضافات (فقط برای سرشکن در بهای خرید).
  final int addition;

  int get discount => lineDiscount + invoiceDiscount;

  /// بعد از تخفیف، قبل از مالیات.
  int get net => gross - discount;
}

class InvoiceCalc {
  const InvoiceCalc(this.lines, this.additions);
  final List<LineCalc> lines;
  final int additions;

  int get gross => lines.fold(0, (s, l) => s + l.gross);
  int get discount => lines.fold(0, (s, l) => s + l.discount);
  int get net => lines.fold(0, (s, l) => s + l.net);
  int get tax => lines.fold(0, (s, l) => s + l.tax);

  /// مبلغ قابل پرداخت.
  int get total => net + tax + additions;

  Money get totalMoney => Money.fromRial(total);
}

class InvoiceError implements Exception {
  const InvoiceError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// [taxable] برای هر سطر می‌گوید مشمول مالیات است یا نه.
/// [vatBp] نرخ مالیات به ده‌هزارم (۱۰٪ = 1000)؛ صفر = بدون مالیات.
/// [allocateAdditions] برای خرید: اضافات روی سطرهای [allocTo] سرشکن شود.
InvoiceCalc calcInvoice({
  required List<InvoiceLine> lines,
  required List<bool> taxable,
  required int vatBp,
  Discount? invoiceDiscount,
  Money? additions,
  List<bool>? allocTo,
}) {
  final gross = <int>[];
  final lineDisc = <int>[];
  for (final l in lines) {
    final g = roundHalfUp(
      BigInt.from(l.unitPrice.rialInt) * BigInt.from(l.qty.milli),
      BigInt.from(1000),
    );
    final d = _discountOf(l.discount, g);
    gross.add(g);
    lineDisc.add(d);
  }
  final afterLine = [
    for (var i = 0; i < lines.length; i++) gross[i] - lineDisc[i],
  ];
  final base = afterLine.fold(0, (s, v) => s + v);
  final invDisc = _discountOf(invoiceDiscount, base);
  final invShares = allocate(invDisc, afterLine);

  final add = additions?.rialInt ?? 0;
  if (add < 0) throw const InvoiceError('اضافات نمی‌تواند منفی باشد.');
  final addWeights = [
    for (var i = 0; i < lines.length; i++)
      (allocTo == null || allocTo[i]) ? afterLine[i] - invShares[i] : 0,
  ];
  final addShares = allocTo == null
      ? List.filled(lines.length, 0)
      : allocate(add, addWeights);

  return InvoiceCalc([
    for (var i = 0; i < lines.length; i++)
      LineCalc(
        gross: gross[i],
        lineDiscount: lineDisc[i],
        invoiceDiscount: invShares[i],
        tax: taxable[i] && vatBp > 0
            ? roundHalfUp(
                BigInt.from(afterLine[i] - invShares[i]) * BigInt.from(vatBp),
                BigInt.from(10000),
              )
            : 0,
        addition: addShares[i],
      ),
  ], add);
}

int _discountOf(Discount? d, int base) {
  if (d == null) return 0;
  final v = d.bp != null
      ? roundHalfUp(BigInt.from(base) * BigInt.from(d.bp!), BigInt.from(10000))
      : d.amount!.rialInt;
  if (v < 0) throw const InvoiceError('تخفیف نمی‌تواند منفی باشد.');
  if (v > base) throw const InvoiceError('تخفیف از مبلغ بیشتر است.');
  return v;
}

/// a/b گرد به نزدیک‌ترین عدد صحیح، نیم به بالا (برای a و b مثبت).
int roundHalfUp(BigInt a, BigInt b) {
  final neg = a.isNegative != b.isNegative;
  final q = (a.abs() * BigInt.two + b.abs()) ~/ (b.abs() * BigInt.two);
  return (neg ? -q : q).toInt();
}

/// پخش [total] به نسبت [weights] با جمع دقیق (روش بزرگ‌ترین باقیمانده).
List<int> allocate(int total, List<int> weights) {
  final sum = weights.fold(0, (s, w) => s + w);
  if (total == 0 || sum == 0) {
    final r = List.filled(weights.length, 0);
    if (total != 0 && weights.isNotEmpty) {
      r[r.length - 1] = total; // بدون وزن: به سطر آخر
    }
    return r;
  }
  final shares = <int>[];
  final rems = <(int, BigInt)>[];
  var given = 0;
  for (var i = 0; i < weights.length; i++) {
    final exact = BigInt.from(total) * BigInt.from(weights[i]);
    final s = (exact ~/ BigInt.from(sum)).toInt();
    shares.add(s);
    given += s;
    rems.add((i, exact.remainder(BigInt.from(sum))));
  }
  rems.sort((a, b) => b.$2.compareTo(a.$2));
  for (var k = 0; k < total - given; k++) {
    shares[rems[k % rems.length].$1]++;
  }
  return shares;
}
