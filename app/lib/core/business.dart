/// پروفایل کسب‌وکار: تنظیماتی که برنامه را برای هر کسب‌وکار سفارشی می‌کند.
///
/// این پروفایل مال «کسب‌وکار» است، نه «دستگاه». دستگاه دوم که وصل شود دقیقاً
/// همین پروفایل (با همان id) را می‌گیرد، پس برنامه روی هر دو یکسان است.
library;

import 'dart:convert';
import 'dart:io' show zlib;

import 'money.dart';

/// نوع کار — فقط برای پیشنهاد پیش‌فرض‌هاست. چیزی که واقعاً برنامه را شکل
/// می‌دهد [Capability]هاست؛ کاربر می‌تواند هر کدام را روشن/خاموش کند.
enum BusinessKind {
  retail('فروشگاهی', 'سوپرمارکت، پوشاک، لوازم، داروخانه'),
  wholesale('پخش و عمده‌فروشی', 'فروش به مغازه‌ها، نسیه و چک'),
  services('خدماتی', 'آرایشگاه، تعمیرات، مشاوره'),
  production('تولیدی و کارگاهی', 'مواد اولیه می‌خری، محصول می‌سازی'),
  other('کار دیگری', 'خودت مشخص کن چه چیزهایی لازم داری');

  const BusinessKind(this.label, this.hint);
  final String label;
  final String hint;
}

/// هر قابلیت یک سؤال ساده درباره روند کار است. جواب‌ها بخش‌های برنامه را
/// روشن یا خاموش می‌کنند. دستیار هوش مصنوعی هم بعداً همین سؤال‌ها را
/// به‌صورت گفتگو می‌پرسد و همین مجموعه را پر می‌کند.
enum Capability {
  inventory('جنس می‌خری و می‌فروشی', 'موجودی انبار خودکار حساب می‌شود'),
  services('خدمت یا کار انجام می‌دهی', 'مثل تعمیر، اصلاح مو، نصب'),
  production(
    'خودت چیزی می‌سازی',
    'مواد اولیه مصرف می‌شود و محصول به انبار می‌آید',
  ),
  credit('نسیه می‌دهی یا می‌گیری', 'حساب بدهکارها و طلبکارها نگه داشته می‌شود'),
  cheques('چک می‌گیری یا می‌دهی', 'سررسید چک‌ها یادآوری می‌شود'),
  barcode('با بارکد کار می‌کنی', 'جنس را با دوربین یا بارکدخوان پیدا کن'),
  expiry('جنست تاریخ انقضا دارد', 'قبل از انقضا خبرت می‌کنیم'),
  multiLocation(
    'بیشتر از یک انبار یا شعبه داری',
    'موجودی هر جا جدا حساب می‌شود',
  );

  const Capability(this.question, this.hint);
  final String question;
  final String hint;
}

/// پیش‌فرض‌های هر نوع کار. فقط نقطه شروع‌اند.
const Map<BusinessKind, Set<Capability>> kindPresets = {
  BusinessKind.retail: {
    Capability.inventory,
    Capability.credit,
    Capability.barcode,
  },
  BusinessKind.wholesale: {
    Capability.inventory,
    Capability.credit,
    Capability.cheques,
  },
  BusinessKind.services: {Capability.services, Capability.credit},
  BusinessKind.production: {
    Capability.inventory,
    Capability.production,
    Capability.credit,
    Capability.cheques,
  },
  BusinessKind.other: {},
};

class BusinessProfile {
  const BusinessProfile({
    required this.id,
    required this.name,
    required this.kind,
    required this.capabilities,
    required this.unit,
    required this.revision,
    required this.createdAt,
    required this.updatedAt,
  });

  /// شناسه یکتای کسب‌وکار (UUID). روی همه دستگاه‌ها یکی است.
  final String id;
  final String name;
  final BusinessKind kind;
  final Set<Capability> capabilities;
  final MoneyUnit unit;

  /// با هر تغییر تنظیمات یکی زیاد می‌شود؛ همگام‌سازی جدیدترین را نگه می‌دارد.
  final int revision;
  final DateTime createdAt;
  final DateTime updatedAt;

  bool has(Capability c) => capabilities.contains(c);

  BusinessProfile copyWith({
    String? name,
    BusinessKind? kind,
    Set<Capability>? capabilities,
    MoneyUnit? unit,
    DateTime? now,
  }) => BusinessProfile(
    id: id,
    name: name ?? this.name,
    kind: kind ?? this.kind,
    capabilities: capabilities ?? this.capabilities,
    unit: unit ?? this.unit,
    revision: revision + 1,
    createdAt: createdAt,
    updatedAt: (now ?? DateTime.now()).toUtc(),
  );

  Map<String, Object?> toJson() => {
    'v': 1,
    'id': id,
    'name': name,
    'kind': kind.name,
    // مرتب، تا JSON دو دستگاه بایت‌به‌بایت یکی باشد
    'caps': (capabilities.map((c) => c.name).toList()..sort()),
    'unit': unit.name,
    'rev': revision,
    'created': createdAt.toUtc().toIso8601String(),
    'updated': updatedAt.toUtc().toIso8601String(),
  };

  factory BusinessProfile.fromJson(Map<String, Object?> j) {
    if (j['v'] != 1) throw const FormatException('نسخه پروفایل ناشناخته است');
    return BusinessProfile(
      id: j['id']! as String,
      name: j['name']! as String,
      kind: BusinessKind.values.byName(j['kind']! as String),
      capabilities: {
        for (final c in (j['caps']! as List))
          Capability.values.byName(c as String),
      },
      unit: MoneyUnit.values.byName(j['unit']! as String),
      revision: j['rev']! as int,
      createdAt: DateTime.parse(j['created']! as String),
      updatedAt: DateTime.parse(j['updated']! as String),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is BusinessProfile &&
      jsonEncode(other.toJson()) == jsonEncode(toJson());

  @override
  int get hashCode => jsonEncode(toJson()).hashCode;
}

/// نشانی سرور همگام‌سازی و کلید دفتر این کسب‌وکار.
class SyncLink {
  const SyncLink(this.url, this.key);
  final String url;
  final String key;
}

/// کد اتصال دستگاه دوم.
///
/// کد خودِ تنظیمات را حمل می‌کند تا دستگاه دوم بدون اینترنت هم دقیقاً همان
/// برنامه را بسازد. اگر همگام‌سازی روشن باشد، نشانی سرور و کلید دفتر هم در کد
/// است و دستگاه دوم بعد از وصل شدن همه داده‌ها را از سرور می‌گیرد.
abstract final class ConnectionCode {
  static const _prefix = 'ZG1';

  /// اگر همگام‌سازی روشن باشد [sync] هم در کد می‌رود تا دستگاه دوم به همان
  /// سرور و همان دفتر وصل شود. در این حالت کد مثل کلید است.
  static String encode(BusinessProfile p, {SyncLink? sync}) {
    final json = {
      ...p.toJson(),
      if (sync != null) 'sync': {'url': sync.url, 'key': sync.key},
    };
    final body = base64Url
        .encode(zlib.encode(utf8.encode(jsonEncode(json))))
        .replaceAll('=', '');
    return '$_prefix-$body-${_checksum(body)}';
  }

  /// اگر کد دست‌کاری یا ناقص کپی شده باشد [FormatException] می‌دهد.
  static BusinessProfile decode(String code) =>
      BusinessProfile.fromJson(_json(code));

  /// نشانی سرور و کلید همگام‌سازی، اگر در کد باشد.
  static SyncLink? decodeSync(String code) {
    final sync = _json(code)['sync'];
    if (sync is! Map) return null;
    final url = sync['url'], key = sync['key'];
    return url is String && key is String ? SyncLink(url, key) : null;
  }

  static Map<String, Object?> _json(String code) {
    // بدنه base64url است و خودش ممکن است «-» داشته باشد؛ پس از دو سر جدا می‌کنیم.
    final s = code.replaceAll(RegExp(r'\s'), '');
    final last = s.lastIndexOf('-');
    if (!s.startsWith('$_prefix-') || last <= _prefix.length) {
      throw const FormatException('این کد اتصال Zena Gostar نیست');
    }
    final body = s.substring(_prefix.length + 1, last);
    if (_checksum(body) != s.substring(last + 1)) {
      throw const FormatException('کد کامل کپی نشده؛ دوباره کپی کن');
    }
    try {
      final padded = body.padRight((body.length + 3) ~/ 4 * 4, '=');
      final json = jsonDecode(
        utf8.decode(zlib.decode(base64Url.decode(padded))),
      );
      return (json as Map).cast<String, Object?>();
    } on FormatException {
      rethrow;
    } catch (_) {
      throw const FormatException('کد خراب است؛ دوباره از دستگاه اول کپی کن');
    }
  }

  /// FNV-1a — فقط برای تشخیص کپی ناقص، نه امنیت.
  static String _checksum(String s) {
    var h = 0x811c9dc5;
    for (final c in s.codeUnits) {
      h ^= c;
      h = (h * 0x01000193) & 0xffffffff;
    }
    return h.toRadixString(36).padLeft(7, '0');
  }
}
