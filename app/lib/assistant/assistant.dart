/// دستیار هوشمند: جمله، عکس فاکتور یا صورتحساب طرف حساب را برای سرور خودمان
/// می‌فرستد و «قصد» برگشتی را به پیش‌نویس فرم تبدیل می‌کند.
///
/// مدل زبانی هیچ عدد نهایی نمی‌سازد و چیزی ثبت نمی‌کند: خروجی‌اش فقط فرم را پر
/// می‌کند؛ موتور حسابداری حساب می‌کند و کاربر تأیید می‌کند.
library;

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';

import '../core/business.dart';
import '../core/digits.dart';
import '../core/jalali.dart';
import '../core/money.dart';
import '../core/quantity.dart';
import '../ledger/chart.dart';
import '../ledger/drafts.dart';
import '../ledger/ledger.dart';
import '../sync/transport.dart';
import '../ui/event_flow.dart';

class AssistantException implements Exception {
  const AssistantException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// آنچه دستیار از حرف کاربر فهمیده.
class AssistantIntent {
  const AssistantIntent(this.json);
  final Map<String, Object?> json;

  String get kind => _str(json['kind']) ?? 'unclear';
  String? get answer => _str(json['answer']);

  /// رویداد است (نه جواب سؤال).
  bool get isEvent => _kinds.containsKey(kind);
  LedgerKind get ledgerKind => _kinds[kind]!;

  static const _kinds = {
    'sale': LedgerKind.sale,
    'purchase': LedgerKind.purchase,
    'service': LedgerKind.service,
    'receive': LedgerKind.receive,
    'pay': LedgerKind.pay,
    'expense': LedgerKind.expense,
  };
}

/// خروجی مدل قابل‌اعتماد نیست: هر مقدار فقط اگر از نوع درست باشد پذیرفته می‌شود.
String? _str(Object? v) => v is String ? v : null;

/// یک سطر از صورتحسابی که سرور از عکس/فایل خوانده، به زبان دفتر خود طرف.
List<CounterpartEntry> counterpartFromServer(Map<String, Object?> json) {
  final toman = json['money_unit'] == 'toman';
  Money m(Object? v) {
    final n = v is num ? v.toInt() : 0;
    return toman ? Money.fromToman(n) : Money.fromRial(n);
  }

  final out = <CounterpartEntry>[];
  for (final r
      in (json['rows'] is List ? json['rows']! as List : const [])
          .whereType<Map>()) {
    final date = _readDate('${r['date']}');
    if (date == null) continue;
    out.add(
      CounterpartEntry.theirs(
        date: date,
        theirDebit: m(r['debit']),
        theirCredit: m(r['credit']),
        ref: _str(r['description']),
      ),
    );
  }
  return out;
}

DateTime? _readDate(String text) {
  final m = RegExp(r'^(\d{4})[/\-.](\d{1,2})[/\-.](\d{1,2})')
      .firstMatch(toEnDigits(text.trim()));
  if (m == null) return null;
  final y = int.parse(m[1]!), mo = int.parse(m[2]!), d = int.parse(m[3]!);
  try {
    return y < 1700 ? jalaliToDate(y, mo, d) : DateTime(y, mo, d);
  } catch (_) {
    return null;
  }
}

/// چیزهایی که مدل برای فهم جمله لازم دارد: اسم کالاها و طرف حساب‌ها، و چند
/// عدد که موتور حساب کرده (برای جواب دادن به سؤال‌ها). شناسه و جزئیات نمی‌رود.
Map<String, Object?> assistantContext(
  Ledger l,
  BusinessProfile profile, {
  DateTime? now,
}) {
  final n = now ?? DateTime.now();
  final unit = profile.unit;
  String m(Money x) => x.format(unit: unit);
  final month = jalaliMonthStart(n), nextMonth = jalaliMonthStart(n, offset: 1);
  final day = DateTime(n.year, n.month, n.day);
  final (owed, owe) = l.partyTotals();
  final balances = l.partyBalances();
  final names = {for (final p in l.parties()) p.id: p.name};
  final debtors =
      balances.entries
          .where((e) => !e.value.isNegative && !e.value.isZero)
          .toList()
        ..sort((a, b) => b.value.compareTo(a.value));
  final low = l.stockList(onlyLow: true);
  final todayIncome = l.incomeStatement(
    from: day,
    to: day.add(const Duration(days: 1)),
  );
  return {
    'today': toEnDigits(formatJalaliShort(n)),
    'money_unit': unit == MoneyUnit.toman ? 'toman' : 'rial',
    'items': [
      for (final i in l.items().take(400)) {'name': i.name, 'unit': i.unit},
    ],
    'parties': [for (final p in l.parties().take(400)) p.name],
    'facts': {
      'فروش امروز': m(todayIncome.netSales),
      'سود امروز': m(todayIncome.netProfit),
      'سود این ماه': m(l.profit(from: month, to: nextMonth)),
      'فروش این ماه': m(l.incomeStatement(from: month, to: nextMonth).netSales),
      'پول صندوق': m(l.balance(SysAccount.cash)),
      'پول بانک': m(l.balance(SysAccount.bank)),
      'ارزش جنس انبار': m(l.balance(SysAccount.inventory)),
      'طلب از دیگران': m(owed),
      'بدهی به دیگران': m(owe),
      if (debtors.isNotEmpty)
        'بیشترین بدهکارها': [
          for (final e in debtors.take(5)) '${names[e.key]}: ${m(e.value)}',
        ].join('، '),
      if (low.isNotEmpty)
        'کالاهای رو به اتمام': [
          for (final r in low.take(10))
            '${r.name} (${r.level.qty.format()} ${r.unit})',
        ].join('، '),
    },
  };
}

String _norm(String s) => s
    .replaceAll('ي', 'ی')
    .replaceAll('ك', 'ک')
    .replaceAll('‌', ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim()
    .toLowerCase();

/// اسم را در فهرست پیدا می‌کند: اول دقیق، بعد اگر فقط یک مورد شامل آن بود.
T? _match<T>(String name, Iterable<T> all, String Function(T) nameOf) {
  final q = _norm(name);
  if (q.isEmpty) return null;
  final exact = all.where((x) => _norm(nameOf(x)) == q).toList();
  if (exact.isNotEmpty) return exact.first;
  final partial = all.where((x) {
    final n = _norm(nameOf(x));
    return n.contains(q) || q.contains(n);
  }).toList();
  return partial.length == 1 ? partial.first : null;
}

/// قصد دستیار ← پیش‌نویس فرم. اسم‌ها با داده‌های خود دستگاه تطبیق داده
/// می‌شوند؛ هر چه پیدا نشود در فرم به کاربر گفته می‌شود.
EventPrefill prefillFromIntent(
  AssistantIntent intent,
  Ledger l,
  MoneyUnit unit, {
  DraftSource source = DraftSource.ai,
}) {
  final j = intent.json;
  Money? money(Object? v) {
    if (v is! num || v < 0) return null;
    return unit == MoneyUnit.toman
        ? Money.fromToman(v.toInt())
        : Money.fromRial(v.toInt());
  }

  String? partyId, unknownParty;
  final partyName = _str(j['party'])?.trim();
  if (partyName != null && partyName.isNotEmpty) {
    final p = _match(partyName, l.parties(), (p) => p.name);
    if (p == null) {
      unknownParty = partyName;
    } else {
      partyId = p.id;
    }
  }

  final items = l.items();
  final lines = <PrefillLine>[], unknownItems = <String>[];
  for (final raw
      in (j['lines'] is List ? j['lines']! as List : const [])
          .whereType<Map>()) {
    final name = '${raw['item'] ?? ''}'.trim();
    final qty = raw['qty'] is num
        ? Qty.tryParse(
            (raw['qty'] as num)
                .toStringAsFixed(3)
                .replaceFirst(RegExp(r'\.?0+$'), ''),
          )
        : null;
    final item = _match(name, items, (i) => i.name);
    if (item == null || qty == null || !qty.isPositive) {
      if (name.isNotEmpty) unknownItems.add(name);
      continue;
    }
    lines.add(
      PrefillLine(
        itemId: item.id,
        qty: qty,
        unitPrice: money(raw['unit_price']),
      ),
    );
  }

  final cheque = j['cheque'] is Map ? (j['cheque'] as Map) : const {};
  return EventPrefill(
    partyId: partyId,
    unknownParty: unknownParty,
    lines: lines,
    unknownItems: unknownItems,
    amount: money(j['amount']),
    discount: money(j['discount']),
    pay: switch (j['payment']) {
      'cash' => PrefillPay.cash,
      'bank' => PrefillPay.card,
      'credit' => PrefillPay.credit,
      'cheque' => PrefillPay.cheque,
      _ => null,
    },
    chequeNumber: _str(cheque['number']),
    chequeBank: _str(cheque['bank']),
    chequeDue: _str(cheque['due_date']),
    category: switch (j['expense_category']) {
      final String c when ExpenseCategory.values.any((e) => e.name == c) =>
        ExpenseCategory.values.byName(c),
      _ => null,
    },
    note: _str(j['note'])?.trim(),
    source: source,
  );
}

/// حرف زدن با سرور دستیار. رابط جداست تا در تست جایش چیز دیگری بنشیند.
abstract class AssistantClient {
  Future<AssistantIntent> ask(String text, Map<String, Object?> context);
  Future<AssistantIntent> invoicePhoto(
    List<int> bytes,
    String fileName,
    Map<String, Object?> context,
  );

  /// سطرهای صورتحساب طرف حساب از عکس، PDF یا فایل متنی.
  Future<List<CounterpartEntry>> statement(List<int> bytes, String fileName);
}

class HttpAssistantClient implements AssistantClient {
  HttpAssistantClient(this.config, {http.Client? client})
    : _client = client ?? http.Client();
  final SyncConfig config;
  final http.Client _client;

  Uri _uri(String path) {
    final base = config.serverUrl.replaceAll(RegExp(r'/+$'), '');
    return Uri.parse('$base/v1/businesses/${config.businessId}/assistant$path');
  }

  Map<String, String> get _auth => {'Authorization': 'Bearer ${config.key}'};

  Future<Map<String, Object?>> _read(
    Future<http.Response> Function() send,
  ) async {
    final http.Response r;
    try {
      r = await send().timeout(const Duration(seconds: 150));
    } on TimeoutException {
      throw const AssistantException('دستیار جواب نداد. دوباره امتحان کن.');
    } on Exception {
      throw const AssistantException(
        'به سرور وصل نشد. دستیار اینترنت می‌خواهد.',
      );
    }
    Object? body;
    try {
      body = jsonDecode(utf8.decode(r.bodyBytes));
    } on FormatException {
      body = null;
    }
    if (r.statusCode == 200 && body is Map) return body.cast<String, Object?>();
    throw AssistantException(
      body is Map && body['detail'] is String
          ? body['detail'] as String
          : 'دستیار خطا داد (${r.statusCode}).',
    );
  }

  Future<Map<String, Object?>> _upload(
    String path,
    List<int> bytes,
    String fileName,
    Map<String, String> fields,
  ) => _read(() async {
    final req = http.MultipartRequest('POST', _uri(path))
      ..headers.addAll(_auth)
      ..fields.addAll(fields)
      ..files.add(
        http.MultipartFile.fromBytes(
          'file',
          bytes,
          filename: fileName,
          contentType: MediaType.parse(_mime(fileName)),
        ),
      );
    return http.Response.fromStream(await _client.send(req));
  });

  static String _mime(String name) {
    final n = name.toLowerCase();
    if (n.endsWith('.png')) return 'image/png';
    if (n.endsWith('.webp')) return 'image/webp';
    if (n.endsWith('.jpg') || n.endsWith('.jpeg') || n.endsWith('.heic')) {
      return 'image/jpeg';
    }
    if (n.endsWith('.pdf')) return 'application/pdf';
    return 'text/plain';
  }

  @override
  Future<AssistantIntent> ask(
    String text,
    Map<String, Object?> context,
  ) async => AssistantIntent(
    await _read(
      () => _client.post(
        _uri(''),
        headers: {..._auth, 'Content-Type': 'application/json; charset=utf-8'},
        body: jsonEncode({'text': text, 'context': context}),
      ),
    ),
  );

  @override
  Future<AssistantIntent> invoicePhoto(
    List<int> bytes,
    String fileName,
    Map<String, Object?> context,
  ) async => AssistantIntent(
    await _upload('/invoice-photo', bytes, fileName, {
      'context': jsonEncode(context),
    }),
  );

  @override
  Future<List<CounterpartEntry>> statement(
    List<int> bytes,
    String fileName,
  ) async => counterpartFromServer(
    await _upload('/statement', bytes, fileName, const {}),
  );
}
