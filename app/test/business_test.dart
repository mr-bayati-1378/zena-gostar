import 'package:flutter_test/flutter_test.dart';
import 'package:zena_gostar/core/actions.dart';
import 'package:zena_gostar/core/business.dart';
import 'package:zena_gostar/core/money.dart';

BusinessProfile _profile({
  BusinessKind kind = BusinessKind.retail,
  Set<Capability>? caps,
  String name = 'فروشگاه رضایی',
}) {
  final t = DateTime.utc(2026, 12, 10, 8);
  return BusinessProfile(
    id: '6f1d1f3e-0000-4000-8000-000000000001',
    name: name,
    kind: kind,
    capabilities: caps ?? kindPresets[kind]!,
    unit: MoneyUnit.toman,
    revision: 1,
    createdAt: t,
    updatedAt: t,
  );
}

void main() {
  group('پیش‌فرض‌ها و کارهای صفحه اصلی', () {
    test('فروشگاه: فروش و خرید دارد، خدمت و تولید ندارد', () {
      final a = homeActions(_profile());
      expect(a.first, EventKind.sale);
      expect(a, contains(EventKind.purchase));
      expect(a, isNot(contains(EventKind.service)));
      expect(a, isNot(contains(EventKind.produce)));
    });

    test('خدماتی: «کار انجام دادم» دارد، خرید جنس ندارد', () {
      final a = homeActions(_profile(kind: BusinessKind.services));
      expect(a.first, EventKind.service);
      expect(a, isNot(contains(EventKind.purchase)));
      expect(a, isNot(contains(EventKind.sale)));
    });

    test('تولیدی: «تولید کردم» دارد', () {
      expect(
        homeActions(_profile(kind: BusinessKind.production)),
        contains(EventKind.produce),
      );
    });

    test('پول گرفتم/دادم/خرج کردم همیشه هست', () {
      for (final k in BusinessKind.values) {
        final a = homeActions(_profile(kind: k));
        expect(
          a,
          containsAll([EventKind.receive, EventKind.pay, EventKind.expense]),
        );
      }
    });
  });

  group('یکسان بودن روی دو دستگاه', () {
    test('JSON رفت و برگشت دقیقاً همان پروفایل را می‌دهد', () {
      final p = _profile();
      expect(BusinessProfile.fromJson(p.toJson()), p);
    });

    test('کد اتصال: دستگاه دوم همان پروفایل را با همان id می‌گیرد', () {
      final onDeviceA = _profile(
        caps: {Capability.inventory, Capability.cheques},
      );
      final onDeviceB = ConnectionCode.decode(ConnectionCode.encode(onDeviceA));
      expect(onDeviceB, onDeviceA);
      expect(onDeviceB.id, onDeviceA.id);
    });

    test('ترتیب قابلیت‌ها روی خروجی اثر ندارد', () {
      final a = _profile(caps: {Capability.cheques, Capability.inventory});
      final b = _profile(caps: {Capability.inventory, Capability.cheques});
      expect(ConnectionCode.encode(a), ConnectionCode.encode(b));
    });

    test('کد ناقص یا دست‌کاری‌شده رد می‌شود', () {
      final code = ConnectionCode.encode(_profile());
      expect(
        () => ConnectionCode.decode(code.substring(0, code.length - 3)),
        throwsFormatException,
      );
      final tampered = code.replaceFirst(RegExp(r'-.'), '-A');
      expect(() => ConnectionCode.decode(tampered), throwsFormatException);
      expect(() => ConnectionCode.decode('سلام'), throwsFormatException);
    });

    test('کدی که داخلش «-» دارد هم درست خوانده می‌شود', () {
      var withDash = 0;
      for (var i = 0; i < 300; i++) {
        final p = _profile(name: 'فروشگاه شماره $i');
        final code = ConnectionCode.encode(p);
        if (code.substring(4, code.lastIndexOf('-')).contains('-')) withDash++;
        expect(ConnectionCode.decode(code), p);
      }
      expect(withDash, greaterThan(0)); // مطمئن شو حالت سخت واقعاً تست شده
    });

    test('فاصله و خط جدید هنگام کپی مشکلی ایجاد نمی‌کند', () {
      final code = ConnectionCode.encode(_profile());
      final messy = '  ${code.substring(0, 20)}\n${code.substring(20)}  ';
      expect(ConnectionCode.decode(messy), _profile());
    });

    test('هر تغییر، revision را زیاد می‌کند ولی id ثابت می‌ماند', () {
      final p = _profile();
      final q = p.copyWith(unit: MoneyUnit.rial);
      expect(q.revision, p.revision + 1);
      expect(q.id, p.id);
    });
  });
}
