/// همگام‌سازی دفتر این دستگاه با سرور.
///
/// - هر ردیفی که این‌جا ساخته یا عوض می‌شود، خودکار (با trigger) در صف فرستادن
///   می‌رود. [SyncEngine.sync] صف را می‌فرستد و بعد تغییر دستگاه‌های دیگر را
///   می‌گیرد و می‌نویسد.
/// - ردیف‌های دفتر (رویداد، سند، حرکت انبار) همان‌طور که روی دستگاه سازنده
///   حساب شده‌اند می‌رسند؛ این‌جا دوباره حساب نمی‌شوند، پس اعداد همه دستگاه‌ها یکی است.
/// - اطلاعات پایه (کالا، طرف حساب ...): آخرین تغییری که به سرور رسیده برنده است.
/// - خلاصه موجودی انبار بعد از هر دریافت از روی حرکت‌ها دوباره ساخته می‌شود.
/// - بدون اینترنت هیچ چیز گم نمی‌شود: صف می‌ماند تا دفعه بعد.
library;

import 'dart:async';

import 'package:sqlite3/sqlite3.dart';
import 'package:uuid/uuid.dart';

import '../data/database.dart';
import 'transport.dart';

export 'transport.dart';

class SyncResult {
  const SyncResult({
    this.pushed = 0,
    this.pulled = 0,
    this.profileChanged = false,
  });
  final int pushed;
  final int pulled;

  /// تنظیمات کسب‌وکار از دستگاه دیگری رسیده.
  final bool profileChanged;
  bool get changedLocal => pulled > 0;
}

/// ستون‌هایی که باید یکتا باشند و ممکن است دو دستگاه جدا از هم یک مقدار بسازند.
const _uniqueColumns = {
  'accounts': ['code'],
  'items': ['code', 'barcode'],
  'item_groups': ['name'],
  'item_units': ['name'],
};

/// کد SQLite برای «کلید خارجی برقرار نیست».
const _foreignKeyFailed = 787;

class SyncEngine {
  SyncEngine(
    this.db, {
    required this.deviceId,
    SyncTransport Function(SyncConfig)? transport,
    DateTime Function()? clock,
    this.deviceName,
  }) : _makeTransport = transport ?? HttpSyncTransport.new,
       _clock = clock ?? DateTime.now;

  final Database db;
  final String deviceId;
  final String? deviceName;
  final SyncTransport Function(SyncConfig) _makeTransport;
  final DateTime Function() _clock;

  static const pushChunk = 500;

  bool _registered = false;
  Future<SyncResult>? _running;
  final _columns = <String, Set<String>>{};

  Row get _ctl => db.select('SELECT * FROM sync_ctl WHERE id = 1').first;

  SyncConfig? get config {
    final c = _ctl;
    final url = c['server_url'] as String?,
        id = c['business_id'] as String?,
        key = c['sync_key'] as String?;
    if (url == null || id == null || key == null) return null;
    return SyncConfig(serverUrl: url, businessId: id, key: key);
  }

  bool get isOn => config != null;

  /// تعداد ردیف‌هایی که هنوز به سرور نرفته‌اند.
  int get pending =>
      db.select('SELECT COUNT(*) c FROM sync_outbox').first['c'] as int;

  DateTime? get lastSyncAt {
    final v = _ctl['last_sync_at'] as String?;
    return v == null ? null : DateTime.parse(v);
  }

  String? get lastError => _ctl['last_error'] as String?;

  List<String> conflicts() => [
    for (final r in db.select(
      'SELECT message FROM sync_conflicts ORDER BY id DESC LIMIT 50',
    ))
      r['message'] as String,
  ];

  void clearConflicts() => db.execute('DELETE FROM sync_conflicts');

  /// همگام‌سازی را روشن می‌کند (یا به سرور دیگری می‌برد).
  void configure(SyncConfig c) {
    final old = config;
    final sameServer =
        old != null &&
        old.serverUrl == c.serverUrl &&
        old.businessId == c.businessId;
    db.execute(
      'UPDATE sync_ctl SET server_url = ?, business_id = ?, sync_key = ?, last_error = NULL'
      '${sameServer ? '' : ', cursor = 0'} WHERE id = 1',
      [c.serverUrl.trim(), c.businessId, c.key],
    );
    _registered = false;
  }

  /// خاموش کردن؛ داده‌های این دستگاه دست نمی‌خورند.
  void disable() {
    db.execute(
      'UPDATE sync_ctl SET server_url = NULL, sync_key = NULL, last_error = NULL WHERE id = 1',
    );
    _registered = false;
  }

  /// صف را می‌فرستد و تغییرهای تازه را می‌گیرد. اگر همین حالا در حال اجراست،
  /// همان اجرا را برمی‌گرداند. خطا را هم در [lastError] نگه می‌دارد و هم پرتاب می‌کند.
  Future<SyncResult> sync() => _running ??= _sync().whenComplete(() {
    _running = null;
  });

  Future<SyncResult> _sync() async {
    final cfg = config;
    if (cfg == null) return const SyncResult();
    final t = _makeTransport(cfg);
    try {
      if (!_registered) {
        await t.register(deviceId, name: deviceName);
        _registered = true;
      }
      final pushed = await _push(t);
      var pulled = 0, profile = false;
      var after = _ctl['cursor'] as int;
      // صفحه‌ای که به ردیفی در صفحه بعد اشاره دارد، با همان صفحه بعد یک‌جا نوشته می‌شود
      var carry = <SyncChange>[];
      while (true) {
        final page = await t.pull(after);
        after = page.next;
        final batch = PullPage(
          [...carry, ...page.changes],
          page.next,
          page.more,
        );
        (int, bool) r;
        try {
          r = _apply(batch);
          carry = [];
        } on SqliteException catch (e) {
          if (e.extendedResultCode != _foreignKeyFailed) rethrow;
          if (page.more) {
            carry = batch.changes;
            continue;
          }
          r = _apply(batch, enforceLinks: false);
          _conflict(
            'بخشی از اطلاعات یک دستگاه دیگر هنوز کامل نرسیده است. '
            'آن دستگاه را به اینترنت وصل کن تا همگام شود.',
          );
        }
        pulled += r.$1;
        profile = profile || r.$2;
        if (!page.more) break;
      }
      db.execute(
        'UPDATE sync_ctl SET last_sync_at = ?, last_error = NULL WHERE id = 1',
        [_clock().toUtc().toIso8601String()],
      );
      return SyncResult(
        pushed: pushed,
        pulled: pulled,
        profileChanged: profile,
      );
    } on SyncException catch (e) {
      db.execute('UPDATE sync_ctl SET last_error = ? WHERE id = 1', [
        e.message,
      ]);
      rethrow;
    }
  }

  // ───────────── فرستادن ─────────────

  Future<int> _push(SyncTransport t) async {
    var total = 0;
    while (true) {
      final rows = db.select(
        'SELECT n, ver, tbl, row_id FROM sync_outbox ORDER BY n LIMIT $pushChunk',
      );
      if (rows.isEmpty) return total;
      final changes = <SyncChange>[];
      for (final r in rows) {
        final table = r['tbl'] as String, id = r['row_id'] as String;
        final pk = syncMasterTables[table] ?? syncLedgerTables[table];
        if (pk == null) continue;
        final found = db.select('SELECT * FROM $table WHERE $pk = ?', [id]);
        if (found.isNotEmpty) {
          changes.add(
            SyncChange(table: table, id: id, data: Map.of(found.first)),
          );
        } else if (table == 'settings') {
          changes.add(
            SyncChange(table: table, id: id, data: {'key': id, 'value': null}),
          );
        }
      }
      if (changes.isNotEmpty) {
        await t.push(deviceId, const Uuid().v4(), changes);
      }
      // فقط همان نسخه‌ای که فرستاده شد؛ اگر ردیفی در این فاصله دوباره عوض شده
      // باشد نسخه‌اش بالا رفته و در صف می‌ماند.
      final del = db.prepare('DELETE FROM sync_outbox WHERE n = ? AND ver = ?');
      try {
        for (final r in rows) {
          del.execute([r['n'], r['ver']]);
        }
      } finally {
        del.close();
      }
      total += changes.length;
    }
  }

  // ───────────── نوشتن تغییر دستگاه‌های دیگر ─────────────

  Set<String> _cols(String table) => _columns[table] ??= {
    for (final r in db.select('PRAGMA table_info($table)')) r['name'] as String,
  };

  /// (تعداد ردیف نوشته‌شده، آیا پروفایل کسب‌وکار عوض شد)
  (int, bool) _apply(PullPage page, {bool enforceLinks = true}) {
    if (page.changes.isEmpty) {
      db.execute('UPDATE sync_ctl SET cursor = ? WHERE id = 1', [page.next]);
      return (0, false);
    }
    var written = 0, profile = false;
    final stock = <(String, String)>{};
    if (!enforceLinks) db.execute('PRAGMA foreign_keys = OFF');
    db.execute('BEGIN IMMEDIATE');
    try {
      // ردیف‌های یک رویداد ممکن است به هر ترتیبی برسند؛ کلید خارجی آخر کار سنجیده شود
      db.execute('PRAGMA defer_foreign_keys = ON');
      db.execute('UPDATE sync_ctl SET applying = 1 WHERE id = 1');
      for (final c in page.changes) {
        final ledgerPk = syncLedgerTables[c.table];
        final masterPk = syncMasterTables[c.table];
        if (ledgerPk != null) {
          if (c.deviceId == deviceId) continue;
          if (!_insertLedgerRow(c, ledgerPk)) continue;
          if (c.table == 'stock_moves') {
            stock.add((
              c.data['item_id']! as String,
              c.data['warehouse_id']! as String,
            ));
          }
          written++;
        } else if (masterPk != null) {
          // تغییر محلیِ هنوز نفرستاده مقدم است؛ خودش بعداً می‌رود و برمی‌گردد
          final pendingLocal = db.select(
            'SELECT 1 FROM sync_outbox WHERE tbl = ? AND row_id = ?',
            [c.table, c.id],
          );
          if (pendingLocal.isNotEmpty) continue;
          if (c.table == 'settings') {
            if (!syncedSettingKeys.contains(c.id)) continue;
            if (c.id == 'profile') profile = true;
            if (c.data['value'] == null) {
              db.execute('DELETE FROM settings WHERE key = ?', [c.id]);
              written++;
              continue;
            }
          }
          _upsertMaster(c, masterPk);
          written++;
        }
      }
      for (final (item, wh) in stock) {
        db.execute(
          'DELETE FROM stock_balances WHERE item_id = ? AND warehouse_id = ?',
          [item, wh],
        );
        db.execute(
          'INSERT INTO stock_balances (item_id, warehouse_id, qty_milli, value) '
          'SELECT item_id, warehouse_id, SUM(qty_milli), SUM(value) FROM stock_moves '
          'WHERE item_id = ? AND warehouse_id = ? GROUP BY item_id, warehouse_id',
          [item, wh],
        );
      }
      db.execute('UPDATE sync_ctl SET applying = 0, cursor = ? WHERE id = 1', [
        page.next,
      ]);
      db.execute('COMMIT');
    } catch (_) {
      // اگر خود COMMIT رد شده باشد تراکنش هنوز باز است
      if (!db.autocommit) db.execute('ROLLBACK');
      rethrow;
    } finally {
      if (!enforceLinks) db.execute('PRAGMA foreign_keys = ON');
    }
    return (written, profile);
  }

  Map<String, Object?> _known(SyncChange c) {
    final cols = _cols(c.table);
    return {
      for (final e in c.data.entries)
        if (cols.contains(e.key)) e.key: e.value,
    };
  }

  /// false اگر ردیف از قبل این‌جا بود.
  bool _insertLedgerRow(SyncChange c, String pk) {
    final exists = db.select('SELECT 1 FROM ${c.table} WHERE $pk = ?', [c.id]);
    if (exists.isNotEmpty) return false;
    final data = _known(c);
    if (c.table == 'events' && data['reverses_id'] != null) {
      final other = db.select('SELECT id FROM events WHERE reverses_id = ?', [
        data['reverses_id'],
      ]);
      if (other.isNotEmpty) {
        // دو دستگاه جدا از هم یک رویداد را برگردانده‌اند. هر دو برگشت در دفتر
        // می‌مانند (اعداد همه دستگاه‌ها یکی بماند) و به کاربر خبر می‌دهیم.
        data['ref_event_id'] ??= data['reverses_id'];
        data['reverses_id'] = null;
        _conflict(
          'یک رویداد روی دو دستگاه هم‌زمان برگردانده شده و اثرش دو بار خنثی شده است. '
          'رویداد اصلی را یک بار دیگر ثبت کن تا حساب درست شود.',
        );
      }
    }
    _insert(c.table, data);
    return true;
  }

  void _upsertMaster(SyncChange c, String pk) {
    final data = _known(c);
    for (final col in _uniqueColumns[c.table] ?? const <String>[]) {
      final v = data[col];
      if (v == null) continue;
      final scope = c.table == 'item_units' ? ' AND item_id = ?' : '';
      final clash = db.select(
        'SELECT $pk AS pk FROM ${c.table} WHERE $col = ? AND $pk <> ?$scope',
        [v, c.id, if (scope.isNotEmpty) data['item_id']],
      );
      if (clash.isEmpty) continue;
      // قاعده یکسان روی همه دستگاه‌ها: ردیفی که شناسه بزرگ‌تر دارد کنار می‌رود
      final local = clash.first['pk'] as String;
      final loser = local.compareTo(c.id) > 0 ? local : c.id;
      final renamed =
          '$v~${loser.substring(0, loser.length < 4 ? loser.length : 4)}';
      if (loser == c.id) {
        data[col] = renamed;
      } else {
        db.execute('UPDATE ${c.table} SET $col = ? WHERE $pk = ?', [
          renamed,
          local,
        ]);
      }
      if (c.table == 'items') {
        _conflict(
          'دو کالا روی دو دستگاه با یک ${col == 'barcode' ? 'بارکد' : 'کد'} ($v) تعریف شده‌اند. '
          'یکی را در «کالاها» اصلاح کن.',
        );
      }
    }
    final cols = data.keys.toList();
    final updates = cols.where((k) => k != pk).map((k) => '$k = excluded.$k');
    db.execute(
      'INSERT INTO ${c.table} (${cols.join(',')}) VALUES (${List.filled(cols.length, '?').join(',')}) '
      'ON CONFLICT($pk) DO ${updates.isEmpty ? 'NOTHING' : 'UPDATE SET ${updates.join(', ')}'}',
      data.values.toList(),
    );
  }

  void _insert(String table, Map<String, Object?> data) {
    final cols = data.keys.toList();
    db.execute(
      'INSERT INTO $table (${cols.join(',')}) VALUES (${List.filled(cols.length, '?').join(',')})',
      data.values.toList(),
    );
  }

  void _conflict(String message) => db.execute(
    'INSERT INTO sync_conflicts (at, message) VALUES (?, ?)',
    [_clock().toUtc().toIso8601String(), message],
  );
}
