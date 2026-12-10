/// مقدار کالا (تعداد، کیلو، متر ...). تا سه رقم اعشار، به‌صورت عدد صحیح
/// «هزارم» نگه داشته می‌شود تا جمع‌ها دقیق بمانند: ۲٫۵ کیلو = 2500.
library;

import 'package:decimal/decimal.dart';

import 'digits.dart';

class Qty implements Comparable<Qty> {
  const Qty.milli(this.milli);

  final int milli;

  static const zero = Qty.milli(0);

  factory Qty.of(int whole) => Qty.milli(whole * 1000);

  /// "۲٫۵" یا "2.5" یا "3". بیش از سه رقم اعشار یا متن نامعتبر → null.
  static Qty? tryParse(String text) {
    final d = Decimal.tryParse(toEnDigits(text.trim()).replaceAll('٫', '.'));
    if (d == null) return null;
    final m = d * Decimal.fromInt(1000);
    if (!m.isInteger) return null;
    return Qty.milli(m.toBigInt().toInt());
  }

  Decimal get value =>
      (Decimal.fromInt(milli) / Decimal.fromInt(1000)).toDecimal();

  Qty operator +(Qty o) => Qty.milli(milli + o.milli);
  Qty operator -(Qty o) => Qty.milli(milli - o.milli);
  Qty operator -() => Qty.milli(-milli);
  bool get isPositive => milli > 0;
  bool get isNegative => milli < 0;

  /// "۲٫۵" — بدون صفرهای اضافه.
  String format() => toFaDigits(value.toString()).replaceAll('.', '٫');

  @override
  String toString() => format();

  @override
  int compareTo(Qty other) => milli.compareTo(other.milli);

  @override
  bool operator ==(Object other) => other is Qty && other.milli == milli;

  @override
  int get hashCode => milli.hashCode;
}
