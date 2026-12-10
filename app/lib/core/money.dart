/// مبلغ پول. همیشه با Decimal و به ریال نگه داشته می‌شود (هرگز double).
library;

import 'package:decimal/decimal.dart';

import 'digits.dart';

/// واحد نمایش مبلغ در رابط کاربری.
enum MoneyUnit {
  toman('تومان'),
  rial('ریال');

  const MoneyUnit(this.label);
  final String label;
}

class Money implements Comparable<Money> {
  const Money._(this.rial);

  /// مقدار دقیق به ریال.
  final Decimal rial;

  static final zero = Money._(Decimal.zero);

  factory Money.fromRial(Object value) => Money._(_toDecimal(value));

  factory Money.fromToman(Object value) =>
      Money._(_toDecimal(value) * Decimal.fromInt(10));

  /// متن واردشده توسط کاربر را می‌خواند.
  /// رقم فارسی/عربی، جداکننده هزارگان (، , ٬) و فاصله را می‌پذیرد.
  /// اگر متن عدد معتبر نباشد null برمی‌گرداند.
  static Money? tryParse(String text, {MoneyUnit unit = MoneyUnit.toman}) {
    final cleaned = toEnDigits(text)
        .replaceAll(RegExp(r'[\s,،٬]'), '')
        .replaceAll('٫', '.')
        .replaceAll(RegExp(r'(تومان|ریال)$'), '');
    if (cleaned.isEmpty) return null;
    final d = Decimal.tryParse(cleaned);
    if (d == null) return null;
    return unit == MoneyUnit.toman ? Money.fromToman(d) : Money.fromRial(d);
  }

  Decimal get toman => (rial / Decimal.fromInt(10)).toDecimal();

  /// مبلغ به ریال صحیح، برای ذخیره در دیتابیس. ریالِ اعشاری وجود ندارد؛
  /// اگر مبلغ کسر ریال داشته باشد خطا می‌دهد (هیچ چیز بی‌صدا گرد نمی‌شود).
  int get rialInt {
    if (!rial.isInteger) {
      throw ArgumentError('مبلغ کسری از ریال دارد: $rial');
    }
    return rial.toBigInt().toInt();
  }

  Money operator +(Money other) => Money._(rial + other.rial);
  Money operator -(Money other) => Money._(rial - other.rial);

  /// ضرب در تعداد/مقدار (مثلاً قیمت واحد × ۳ کارتن).
  Money times(Object quantity) => Money._(rial * _toDecimal(quantity));

  bool get isNegative => rial < Decimal.zero;
  bool get isZero => rial == Decimal.zero;

  /// نمایش برای کاربر: "۱٬۲۵۰٬۰۰۰ تومان"
  /// اعشار فقط وقتی نشان داده می‌شود که واقعاً وجود دارد (هیچ عددی گرد نمی‌شود).
  String format({MoneyUnit unit = MoneyUnit.toman, bool withUnit = true}) {
    final value = unit == MoneyUnit.toman ? toman : rial;
    final body = toFaDigits(_group(value));
    return withUnit ? '$body ${unit.label}' : body;
  }

  @override
  String toString() => format();

  @override
  int compareTo(Money other) => rial.compareTo(other.rial);

  @override
  bool operator ==(Object other) => other is Money && other.rial == rial;

  @override
  int get hashCode => rial.hashCode;

  static Decimal _toDecimal(Object value) => switch (value) {
    Decimal d => d,
    int i => Decimal.fromInt(i),
    BigInt b => Decimal.fromBigInt(b),
    String s => Decimal.parse(s),
    _ => throw ArgumentError(
      'مبلغ باید Decimal، int یا String باشد، نه ${value.runtimeType}. '
      'double مجاز نیست چون دقیق نیست.',
    ),
  };

  static String _group(Decimal value) {
    final negative = value < Decimal.zero;
    final parts = value.abs().toString().split('.');
    final intPart = parts[0];
    final b = StringBuffer();
    for (var i = 0; i < intPart.length; i++) {
      if (i > 0 && (intPart.length - i) % 3 == 0) b.write('٬');
      b.write(intPart[i]);
    }
    if (parts.length > 1) b.write('٫${parts[1]}');
    return negative ? '−$b' : b.toString();
  }
}
