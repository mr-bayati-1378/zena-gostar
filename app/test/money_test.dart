import 'package:decimal/decimal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zena_gostar/core/digits.dart';
import 'package:zena_gostar/core/money.dart';

void main() {
  group('digits', () {
    test('انگلیسی ↔ فارسی', () {
      expect(toFaDigits('1405/09/20'), '۱۴۰۵/۰۹/۲۰');
      expect(toEnDigits('۱۲۳٤٥'), '12345'); // ٤٥ عربی
    });
  });

  group('Money', () {
    test('تومان به ریال ذخیره می‌شود', () {
      expect(Money.fromToman(1500).rial, Decimal.fromInt(15000));
      expect(Money.fromRial(15000).toman, Decimal.fromInt(1500));
    });

    test('نمایش با جداکننده و رقم فارسی', () {
      expect(Money.fromToman(1250000).format(), '۱٬۲۵۰٬۰۰۰ تومان');
      expect(
        Money.fromToman(1250000).format(unit: MoneyUnit.rial),
        '۱۲٬۵۰۰٬۰۰۰ ریال',
      );
      expect(Money.fromToman(999).format(withUnit: false), '۹۹۹');
      expect(Money.zero.format(), '۰ تومان');
    });

    test('ریالی که بر ۱۰ بخش‌پذیر نیست گرد نمی‌شود', () {
      expect(Money.fromRial(12345).format(), '۱٬۲۳۴٫۵ تومان');
    });

    test('مبلغ منفی', () {
      expect(
        (Money.fromToman(100) - Money.fromToman(300)).format(),
        '−۲۰۰ تومان',
      );
    });

    test('ورودی کاربر با رقم فارسی و جداکننده', () {
      expect(Money.tryParse('۱٬۲۵۰٬۰۰۰'), Money.fromToman(1250000));
      expect(Money.tryParse('1,250,000 تومان'), Money.fromToman(1250000));
      expect(
        Money.tryParse('۵۰۰۰', unit: MoneyUnit.rial),
        Money.fromRial(5000),
      );
      expect(Money.tryParse(''), isNull);
      expect(Money.tryParse('سلام'), isNull);
    });

    test('جمع و ضرب دقیق است (بدون خطای اعشار)', () {
      // 0.1 + 0.2 با double می‌شود 0.30000000000000004
      final a = Money.fromRial('0.1') + Money.fromRial('0.2');
      expect(a.rial, Decimal.parse('0.3'));
      expect(Money.fromToman(45000).times(3), Money.fromToman(135000));
      expect(Money.fromToman(45000).times('2.5'), Money.fromToman(112500));
    });

    test('double پذیرفته نمی‌شود', () {
      expect(() => Money.fromToman(1.5), throwsArgumentError);
    });
  });
}
