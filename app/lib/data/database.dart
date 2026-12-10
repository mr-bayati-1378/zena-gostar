/// دیتابیس محلی SQLite: ساخت جدول‌ها و مهاجرت نسخه‌ها.
///
/// قواعد طراحی (برای همگام‌سازی آینده):
/// - کلید همه جدول‌ها UUID متنی است؛ دو دستگاه هیچ‌وقت شناسه تکراری نمی‌سازند.
///   حساب‌ها/انبارهای سیستمی شناسه ثابت دارند ('sys:cash'، 'wh:main') تا روی
///   همه دستگاه‌ها یکی باشند.
/// - هر ردیف می‌گوید روی کدام دستگاه ساخته شده (device_id).
/// - «دفتر» تغییرناپذیر است: رویداد، سطر فاکتور، سطر سند، حرکت انبار، تطبیق
///   بانکی و لاگ. خود دیتابیس با trigger جلوی UPDATE/DELETE را می‌گیرد.
///   اصلاح = رویداد معکوس یا برگشتی.
/// - جدول‌های «خلاصه» (stock_balances، cheques.status) فقط برای سرعت‌اند و
///   همیشه از روی دفتر قابل بازسازی‌اند.
/// - پول: ریال، عدد صحیح. مقدار: هزارم واحد، عدد صحیح. نرخ: در ده‌هزار (۱۰٪ = 1000).
library;

import 'package:sqlite3/sqlite3.dart';

const schemaVersion = 2;

Database openLedgerDb(String path) => _prepare(sqlite3.open(path));

Database openLedgerDbInMemory() => _prepare(sqlite3.openInMemory());

Database _prepare(Database db) {
  db.execute('PRAGMA foreign_keys = ON;');
  db.execute('PRAGMA journal_mode = WAL;'); // امن‌تر هنگام قطع برق
  db.execute('PRAGMA synchronous = NORMAL;');
  _migrate(db);
  return db;
}

void _migrate(Database db) {
  final current = db.select('PRAGMA user_version').first.columnAt(0) as int;
  if (current >= schemaVersion) return;
  db.execute('BEGIN');
  try {
    if (current < 1) db.execute(_v1);
    if (current < 2) db.execute(_v2);
    db.execute('PRAGMA user_version = $schemaVersion');
    db.execute('COMMIT');
  } catch (_) {
    db.execute('ROLLBACK');
    rethrow;
  }
}

const _immutable = [
  'events',
  'event_lines',
  'journal_lines',
  'stock_moves',
  'bank_statements',
  'reconciled_lines',
  'audit_log',
];

final _v1 =
    '''
-- ───────── اطلاعات پایه (قابل ویرایش، هر تغییر در audit_log) ─────────

CREATE TABLE settings (
  key    TEXT PRIMARY KEY,
  value  TEXT NOT NULL
);

-- طرح حساب درختی: گروه ← کل ← معین. طرف حساب‌ها «تفصیلی»اند (party_id روی سطر سند).
CREATE TABLE accounts (
  id          TEXT PRIMARY KEY,
  code        TEXT NOT NULL UNIQUE,
  name        TEXT NOT NULL,
  type        TEXT NOT NULL CHECK (type IN ('asset','liability','equity','income','expense')),
  parent_id   TEXT REFERENCES accounts(id),
  -- صندوق/بانک‌های تعریف‌شده کاربر: 'cash' یا 'bank'
  money_kind  TEXT CHECK (money_kind IN ('cash','bank')),
  system_key  TEXT UNIQUE,
  archived    INTEGER NOT NULL DEFAULT 0,
  created_at  TEXT NOT NULL,
  device_id   TEXT NOT NULL
);
CREATE INDEX accounts_parent ON accounts(parent_id);

CREATE TABLE parties (
  id           TEXT PRIMARY KEY,
  name         TEXT NOT NULL,
  phone        TEXT,
  national_id  TEXT,
  economic_code TEXT,
  address      TEXT,
  credit_limit INTEGER CHECK (credit_limit >= 0),
  archived     INTEGER NOT NULL DEFAULT 0,
  created_at   TEXT NOT NULL,
  device_id    TEXT NOT NULL
);

CREATE TABLE warehouses (
  id          TEXT PRIMARY KEY,
  name        TEXT NOT NULL,
  archived    INTEGER NOT NULL DEFAULT 0,
  created_at  TEXT NOT NULL,
  device_id   TEXT NOT NULL
);

CREATE TABLE item_groups (
  id          TEXT PRIMARY KEY,
  name        TEXT NOT NULL UNIQUE,
  created_at  TEXT NOT NULL,
  device_id   TEXT NOT NULL
);

-- کالا (goods، انبار دارد) یا خدمت (service، انبار ندارد).
CREATE TABLE items (
  id             TEXT PRIMARY KEY,
  name           TEXT NOT NULL,
  kind           TEXT NOT NULL DEFAULT 'goods' CHECK (kind IN ('goods','service')),
  unit           TEXT NOT NULL,
  group_id       TEXT REFERENCES item_groups(id),
  code           TEXT UNIQUE,
  barcode        TEXT UNIQUE,
  sale_price     INTEGER CHECK (sale_price >= 0),
  purchase_price INTEGER CHECK (purchase_price >= 0),
  tax_exempt     INTEGER NOT NULL DEFAULT 0,
  min_stock      INTEGER CHECK (min_stock >= 0),
  archived       INTEGER NOT NULL DEFAULT 0,
  created_at     TEXT NOT NULL,
  device_id      TEXT NOT NULL
);
CREATE INDEX items_name ON items(name);

-- واحد فرعی: «کارتن» = ۱۲ «عدد» → factor_milli = 12000
CREATE TABLE item_units (
  id            TEXT PRIMARY KEY,
  item_id       TEXT NOT NULL REFERENCES items(id),
  name          TEXT NOT NULL,
  factor_milli  INTEGER NOT NULL CHECK (factor_milli > 0),
  UNIQUE (item_id, name)
);

-- پیش‌نویس‌ها و پیش‌فاکتورها: قابل ویرایش، هیچ اثر حسابداری ندارند.
CREATE TABLE saved_drafts (
  id          TEXT PRIMARY KEY,
  kind        TEXT NOT NULL,
  title       TEXT,
  body        TEXT NOT NULL,
  source      TEXT NOT NULL DEFAULT 'user' CHECK (source IN ('user','ai','ocr')),
  status      TEXT NOT NULL DEFAULT 'open' CHECK (status IN ('open','posted','cancelled')),
  event_id    TEXT REFERENCES events(id),
  created_at  TEXT NOT NULL,
  updated_at  TEXT NOT NULL,
  device_id   TEXT NOT NULL
);

-- ───────── دفتر (تغییرناپذیر) ─────────

CREATE TABLE events (
  id            TEXT PRIMARY KEY,
  kind          TEXT NOT NULL,
  seq           INTEGER,               -- شماره فاکتور/سند در هر نوع
  occurred_at   TEXT NOT NULL,
  party_id      TEXT REFERENCES parties(id),
  warehouse_id  TEXT REFERENCES warehouses(id),
  amount        INTEGER NOT NULL CHECK (amount >= 0),
  paid          INTEGER NOT NULL DEFAULT 0 CHECK (paid >= 0),
  gross         INTEGER NOT NULL DEFAULT 0,
  discount      INTEGER NOT NULL DEFAULT 0,
  tax           INTEGER NOT NULL DEFAULT 0,
  additions     INTEGER NOT NULL DEFAULT 0,
  cheque_id     TEXT REFERENCES cheques(id),
  ref_event_id  TEXT REFERENCES events(id),     -- برگشتی ← فاکتور اصلی
  reverses_id   TEXT UNIQUE REFERENCES events(id),
  source        TEXT NOT NULL DEFAULT 'user',   -- user | ai | ocr
  meta          TEXT,                           -- JSON: تغییر وضعیت چک‌ها و ...
  note          TEXT,
  created_at    TEXT NOT NULL,
  device_id     TEXT NOT NULL
);
CREATE INDEX events_occurred ON events(occurred_at);
CREATE INDEX events_party ON events(party_id);
CREATE INDEX events_kind_seq ON events(kind, seq);
CREATE INDEX events_ref ON events(ref_event_id) WHERE ref_event_id IS NOT NULL;

CREATE TABLE event_lines (
  id            TEXT PRIMARY KEY,
  event_id      TEXT NOT NULL REFERENCES events(id),
  line_no       INTEGER NOT NULL,
  item_id       TEXT NOT NULL REFERENCES items(id),
  qty_milli     INTEGER NOT NULL CHECK (qty_milli > 0),
  unit_price    INTEGER NOT NULL CHECK (unit_price >= 0),
  discount      INTEGER NOT NULL DEFAULT 0 CHECK (discount >= 0),
  tax           INTEGER NOT NULL DEFAULT 0 CHECK (tax >= 0),
  net           INTEGER NOT NULL,       -- بعد از تخفیف، قبل از مالیات
  expires_on    TEXT,
  UNIQUE (event_id, line_no)
);
CREATE INDEX event_lines_item ON event_lines(item_id);

CREATE TABLE journal_lines (
  id          TEXT PRIMARY KEY,
  event_id    TEXT NOT NULL REFERENCES events(id),
  account_id  TEXT NOT NULL REFERENCES accounts(id),
  party_id    TEXT REFERENCES parties(id),
  cheque_id   TEXT REFERENCES cheques(id),
  debit       INTEGER NOT NULL DEFAULT 0 CHECK (debit >= 0),
  credit      INTEGER NOT NULL DEFAULT 0 CHECK (credit >= 0),
  memo        TEXT,
  CHECK ((debit = 0) <> (credit = 0))
);
CREATE INDEX journal_event ON journal_lines(event_id);
CREATE INDEX journal_account ON journal_lines(account_id);
CREATE INDEX journal_party ON journal_lines(party_id) WHERE party_id IS NOT NULL;

CREATE TABLE stock_moves (
  id            TEXT PRIMARY KEY,
  event_id      TEXT NOT NULL REFERENCES events(id),
  item_id       TEXT NOT NULL REFERENCES items(id),
  warehouse_id  TEXT NOT NULL REFERENCES warehouses(id),
  qty_milli     INTEGER NOT NULL CHECK (qty_milli <> 0),
  value         INTEGER NOT NULL,
  occurred_at   TEXT NOT NULL
);
CREATE INDEX stock_item ON stock_moves(item_id, warehouse_id);

-- خلاصه موجودی هر کالا در هر انبار؛ بازسازی‌پذیر از stock_moves.
CREATE TABLE stock_balances (
  item_id       TEXT NOT NULL REFERENCES items(id),
  warehouse_id  TEXT NOT NULL REFERENCES warehouses(id),
  qty_milli     INTEGER NOT NULL,
  value         INTEGER NOT NULL,
  PRIMARY KEY (item_id, warehouse_id)
);

-- چک‌ها. مشخصات چک ثابت است؛ status خلاصه آخرین رویداد چک است.
CREATE TABLE cheques (
  id          TEXT PRIMARY KEY,
  direction   TEXT NOT NULL CHECK (direction IN ('in','out')),
  number      TEXT NOT NULL,
  bank        TEXT NOT NULL,
  due_date    TEXT NOT NULL,
  amount      INTEGER NOT NULL CHECK (amount > 0),
  party_id    TEXT NOT NULL REFERENCES parties(id),
  -- in:  inHand | deposited | cleared | bounced | endorsed | returned
  -- out: issued | cleared | bounced
  -- void: رویداد سازنده‌اش برگشت خورده
  status      TEXT NOT NULL,
  holder_id   TEXT REFERENCES parties(id),   -- چک خرج‌شده دست کیست
  bank_account_id TEXT REFERENCES accounts(id),
  created_at  TEXT NOT NULL,
  device_id   TEXT NOT NULL
);
CREATE INDEX cheques_due ON cheques(status, due_date);

-- مغایرت‌گیری بانکی: هر صورتحساب بانک و سطرهایی که با آن تطبیق خورده‌اند.
CREATE TABLE bank_statements (
  id               TEXT PRIMARY KEY,
  account_id       TEXT NOT NULL REFERENCES accounts(id),
  statement_date   TEXT NOT NULL,
  closing_balance  INTEGER NOT NULL,
  created_at       TEXT NOT NULL,
  device_id        TEXT NOT NULL
);
CREATE TABLE reconciled_lines (
  journal_line_id  TEXT PRIMARY KEY REFERENCES journal_lines(id),
  statement_id     TEXT NOT NULL REFERENCES bank_statements(id)
);

CREATE TABLE audit_log (
  id         TEXT PRIMARY KEY,
  at         TEXT NOT NULL,
  device_id  TEXT NOT NULL,
  action     TEXT NOT NULL,
  entity     TEXT NOT NULL,
  entity_id  TEXT NOT NULL,
  detail     TEXT
);

INSERT INTO settings (key, value) VALUES ('vat_rate_bp', '1000'), ('vat_enabled', '0');

${_immutable.map((t) => '''
CREATE TRIGGER ${t}_no_update BEFORE UPDATE ON $t
BEGIN SELECT RAISE(ABORT, '$t is immutable: post a reversing event instead'); END;
CREATE TRIGGER ${t}_no_delete BEFORE DELETE ON $t
BEGIN SELECT RAISE(ABORT, '$t is immutable: post a reversing event instead'); END;
''').join()}
''';

// ───────────── نسخه ۲: همگام‌سازی ─────────────

/// جدول‌های اطلاعات پایه که بین دستگاه‌ها همگام می‌شوند (آخرین تغییر برنده است).
/// کلید: اسم جدول، مقدار: ستون کلید اصلی.
const syncMasterTables = {
  'accounts': 'id',
  'parties': 'id',
  'warehouses': 'id',
  'item_groups': 'id',
  'items': 'id',
  'item_units': 'id',
  'cheques': 'id',
  'saved_drafts': 'id',
  'settings': 'key',
};

/// جدول‌های دفتر که همگام می‌شوند (فقط اضافه می‌شوند، هیچ‌وقت عوض نمی‌شوند).
const syncLedgerTables = {
  'events': 'id',
  'event_lines': 'id',
  'journal_lines': 'id',
  'stock_moves': 'id',
  'bank_statements': 'id',
  'reconciled_lines': 'journal_line_id',
  'audit_log': 'id',
};

/// تنظیم‌هایی که مال کسب‌وکارند (نه این دستگاه) و همگام می‌شوند.
const syncedSettingKeys = [
  'vat_enabled',
  'vat_rate_bp',
  'locked_until',
  'profile',
];

final _settingKeys = syncedSettingKeys.map((k) => "'$k'").join(',');

String _syncTriggers() {
  final b = StringBuffer();
  void trigger(
    String table,
    String pk,
    String on, {
    String? extra,
    String row = 'NEW',
  }) {
    b.writeln(
      'CREATE TRIGGER sync_${table}_${on.toLowerCase()} AFTER $on ON $table\n'
      'WHEN (SELECT applying FROM sync_ctl) = 0'
      '${extra == null ? '' : ' AND $extra'}\n'
      'BEGIN\n'
      // جای ردیف در صف عوض نمی‌شود (ترتیب ساخت حفظ شود)؛ فقط نسخه‌اش بالا می‌رود
      "  INSERT OR IGNORE INTO sync_outbox (tbl, row_id) VALUES ('$table', $row.$pk);\n"
      "  UPDATE sync_outbox SET ver = ver + 1 WHERE tbl = '$table' AND row_id = $row.$pk;\n"
      'END;',
    );
  }

  for (final MapEntry(key: t, value: pk) in syncMasterTables.entries) {
    if (t == 'settings') {
      trigger(t, pk, 'INSERT', extra: 'NEW.key IN ($_settingKeys)');
      trigger(t, pk, 'UPDATE', extra: 'NEW.key IN ($_settingKeys)');
      trigger(t, pk, 'DELETE', extra: 'OLD.key IN ($_settingKeys)', row: 'OLD');
    } else {
      // ردیف‌های سیستمی روی همه دستگاه‌ها یکسان ساخته می‌شوند؛ ساخته شدنشان
      // فرستاده نمی‌شود (ولی تغییرشان چرا).
      trigger(
        t,
        pk,
        'INSERT',
        extra: "NEW.$pk NOT LIKE 'sys:%' AND NEW.$pk <> 'wh:main'",
      );
      trigger(t, pk, 'UPDATE');
    }
  }
  for (final MapEntry(key: t, value: pk) in syncLedgerTables.entries) {
    trigger(t, pk, 'INSERT');
  }
  return b.toString();
}

/// هر چه قبل از این نسخه ثبت شده در صف فرستادن می‌رود تا اولین همگام‌سازی
/// کل دفتر را به سرور بدهد.
String _syncBackfill() {
  final b = StringBuffer();
  final all = {...syncMasterTables, ...syncLedgerTables};
  for (final MapEntry(key: t, value: pk) in all.entries) {
    final where = t == 'settings'
        ? "key IN ($_settingKeys) AND NOT (key = 'vat_enabled' AND value = '0') "
              "AND NOT (key = 'vat_rate_bp' AND value = '1000')"
        : syncMasterTables.containsKey(t)
        ? "$pk NOT LIKE 'sys:%' AND $pk <> 'wh:main'"
        : '1';
    b.writeln(
      "INSERT INTO sync_outbox (tbl, row_id) SELECT '$t', $pk FROM $t WHERE $where ORDER BY rowid;",
    );
  }
  return b.toString();
}

final _v2 =
    '''
-- وضعیت همگام‌سازی این دستگاه (یک ردیف).
CREATE TABLE sync_ctl (
  id            INTEGER PRIMARY KEY CHECK (id = 1),
  -- 1 یعنی داریم تغییر دستگاه‌های دیگر را می‌نویسیم؛ نباید دوباره در صف فرستادن برود
  applying      INTEGER NOT NULL DEFAULT 0,
  server_url    TEXT,
  business_id   TEXT,
  sync_key      TEXT,
  cursor        INTEGER NOT NULL DEFAULT 0,   -- آخرین شماره تغییری که از سرور گرفته‌ایم
  last_sync_at  TEXT,
  last_error    TEXT
);
INSERT INTO sync_ctl (id) VALUES (1);

-- صف فرستادن: ردیف‌هایی که روی این دستگاه ساخته یا عوض شده‌اند، به ترتیب.
CREATE TABLE sync_outbox (
  n       INTEGER PRIMARY KEY AUTOINCREMENT,
  tbl     TEXT NOT NULL,
  row_id  TEXT NOT NULL,
  -- با هر تغییر دوباره ردیف بالا می‌رود؛ اگر وسط فرستادن عوض شود در صف می‌ماند
  ver     INTEGER NOT NULL DEFAULT 0,
  UNIQUE (tbl, row_id)
);

-- چیزهایی که هنگام یکی کردن دو دستگاه با هم نخواند و کاربر باید بداند.
CREATE TABLE sync_conflicts (
  id       INTEGER PRIMARY KEY AUTOINCREMENT,
  at       TEXT NOT NULL,
  message  TEXT NOT NULL
);

${_syncBackfill()}
${_syncTriggers()}
''';
