-- Zena Gostar: جدول‌های سرور همگام‌سازی.
--
-- سرور «دفتر تغییرات» هر کسب‌وکار را نگه می‌دارد، نه خود حساب‌ها را: هر ردیفی
-- که روی یک دستگاه ساخته یا عوض می‌شود، یک «تغییر» با شماره ترتیبی است و
-- دستگاه‌های دیگر به همان ترتیب می‌گیرندش. محاسبه حسابداری فقط روی دستگاه است.

create table if not exists businesses (
  id          uuid primary key,
  -- SHA-256 کلید همگام‌سازی (کلید ۲۵۶ بیتی تصادفی است؛ خودش ذخیره نمی‌شود)
  key_hash    bytea not null,
  -- آخرین شماره تغییر این کسب‌وکار. قفل همین ردیف، push ها را پشت سر هم می‌کند
  -- تا شماره‌ها بدون جاافتادگی و به ترتیب commit دیده شوند.
  last_seq    bigint not null default 0,
  created_at  timestamptz not null default now()
);

create table if not exists devices (
  business_id   uuid not null references businesses (id) on delete cascade,
  id            uuid not null,
  name          text,
  created_at    timestamptz not null default now(),
  last_seen_at  timestamptz not null default now(),
  primary key (business_id, id)
);

-- هر push یک دسته است؛ تکرار همان دسته (قطع شدن اینترنت وسط کار) بی‌اثر است.
create table if not exists push_batches (
  business_id  uuid not null references businesses (id) on delete cascade,
  id           uuid not null,
  device_id    uuid not null,
  first_seq    bigint not null,
  last_seq     bigint not null,
  created_at   timestamptz not null default now(),
  primary key (business_id, id)
);

create table if not exists changes (
  business_id  uuid not null references businesses (id) on delete cascade,
  seq          bigint not null,
  batch_id     uuid not null,
  device_id    uuid not null,
  tbl          text not null,
  row_id       text not null,
  data         jsonb not null,
  created_at   timestamptz not null default now(),
  primary key (business_id, seq)
);

-- ردیف‌های دفتر تغییرناپذیرند: هر کدام فقط یک بار پذیرفته می‌شود.
create unique index if not exists changes_ledger_once
  on changes (business_id, tbl, row_id)
  where tbl in ('events', 'event_lines', 'journal_lines', 'stock_moves',
                'bank_statements', 'reconciled_lines', 'audit_log');
