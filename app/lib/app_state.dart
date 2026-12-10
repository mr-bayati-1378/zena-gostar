/// وضعیت سراسری برنامه: پروفایل کسب‌وکار فعلی، دفتر و همگام‌سازی.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import 'assistant/assistant.dart';
import 'core/business.dart';
import 'core/money.dart';
import 'data/database.dart';
import 'data/profile_store.dart';
import 'ledger/ledger.dart';
import 'sync/sync_engine.dart';

class AppController extends ChangeNotifier {
  AppController(
    this._store,
    this._profile,
    this.ledger, {
    SyncEngine? sync,
    this.assistantOverride,
  }) : sync =
           sync ??
           SyncEngine(
             ledger.db,
             deviceId: ledger.deviceId,
             deviceName: Platform.operatingSystem,
           ) {
    // دستگاهی که قبل از این نسخه راه افتاده: پروفایلش را در دفتر هم بگذار
    final p = _profile;
    if (p != null && ledger.profileJson == null) {
      ledger.profileJson = jsonEncode(p.toJson());
    }
    if (this.sync.isOn) _startAutoSync();
  }

  final ProfileStore _store;
  BusinessProfile? _profile;

  /// [ledger] خالی باشد، دیتابیس در حافظه ساخته می‌شود (برای تست).
  static Future<AppController> load(
    ProfileStore store, {
    Ledger? ledger,
    SyncEngine? sync,
    AssistantClient? assistant,
  }) async => AppController(
    store,
    await store.load(),
    ledger ??
        Ledger.open(openLedgerDbInMemory(), deviceId: await store.deviceId()),
    sync: sync,
    assistantOverride: assistant,
  );

  /// دفاتر و انبار این کسب‌وکار.
  final Ledger ledger;

  /// همگام‌سازی با دستگاه‌های دیگر همین کسب‌وکار.
  final SyncEngine sync;

  /// برای تست: به جای سرور واقعی دستیار.
  final AssistantClient? assistantOverride;

  /// دستیار هوشمند روی همان سرور همگام‌سازی؛ خالی یعنی سرور تنظیم نشده.
  AssistantClient? get assistant {
    if (assistantOverride != null) return assistantOverride;
    final c = sync.config;
    return c == null ? null : HttpAssistantClient(c);
  }

  Timer? _soon, _every;
  bool _syncing = false;
  bool get syncing => _syncing;

  /// بعد از هر ثبت در دفاتر صدا زده می‌شود تا صفحه‌ها اعداد تازه را نشان دهند
  /// و (اگر همگام‌سازی روشن است) تغییر چند لحظه بعد فرستاده شود.
  void ledgerChanged() {
    notifyListeners();
    if (sync.isOn) {
      _soon?.cancel();
      _soon = Timer(const Duration(seconds: 2), () => unawaited(syncNow()));
    }
  }

  BusinessProfile? get profile => _profile;
  bool get isSetUp => _profile != null;

  /// کسب‌وکار تازه — پایان راه‌اندازی اولیه.
  Future<void> createBusiness({
    required String name,
    required BusinessKind kind,
    required Set<Capability> capabilities,
    required MoneyUnit unit,
  }) async {
    final now = DateTime.now().toUtc();
    await _set(
      BusinessProfile(
        id: const Uuid().v4(),
        name: name.trim(),
        kind: kind,
        capabilities: Set.unmodifiable(capabilities),
        unit: unit,
        revision: 1,
        createdAt: now,
        updatedAt: now,
      ),
    );
  }

  /// وصل شدن به کسب‌وکار موجود: پروفایل دقیقاً همان است که روی دستگاه اول بود.
  /// اگر کد اتصال نشانی سرور داشته باشد، داده‌ها هم از سرور گرفته می‌شوند.
  Future<void> joinBusiness(BusinessProfile profile, {SyncLink? link}) async {
    await _set(profile);
    if (link != null) {
      sync.configure(
        SyncConfig(serverUrl: link.url, businessId: profile.id, key: link.key),
      );
      _startAutoSync();
      unawaited(syncNow());
    }
  }

  Future<void> update({
    String? name,
    Set<Capability>? capabilities,
    MoneyUnit? unit,
  }) async {
    final p = _profile;
    if (p == null) return;
    await _set(p.copyWith(name: name, capabilities: capabilities, unit: unit));
    if (sync.isOn) ledgerChanged();
  }

  Future<void> _set(BusinessProfile p) async {
    await _store.save(p);
    _profile = p;
    ledger.profileJson = jsonEncode(p.toJson());
    notifyListeners();
  }

  // ───────────── همگام‌سازی ─────────────

  /// نشانی و کلید برای کد اتصال دستگاه دوم (اگر همگام‌سازی روشن است).
  SyncLink? get syncLink {
    final c = sync.config;
    return c == null ? null : SyncLink(c.serverUrl, c.key);
  }

  /// همگام‌سازی را با سرور [serverUrl] روشن می‌کند. کلید دفتر همین‌جا ساخته
  /// می‌شود و فقط با کد اتصال به دستگاه‌های دیگر می‌رسد.
  /// اگر سرور جواب ندهد [SyncException] می‌دهد و چیزی روشن نمی‌شود.
  Future<void> enableSync(String serverUrl) async {
    final p = _profile!;
    final url = serverUrl.trim().replaceAll(RegExp(r'/+$'), '');
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
      throw const SyncException(
        'نشانی سرور را کامل بنویس، مثل https://sync.example.ir',
      );
    }
    final old = sync.config;
    final rnd = Random.secure();
    final key = [
      for (var i = 0; i < 32; i++)
        rnd.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ].join();
    sync.configure(SyncConfig(serverUrl: url, businessId: p.id, key: key));
    try {
      await syncNow(rethrowErrors: true);
    } on SyncException {
      if (old == null) {
        sync.disable();
      } else {
        sync.configure(old);
      }
      notifyListeners();
      rethrow;
    }
    _startAutoSync();
  }

  void disableSync() {
    _soon?.cancel();
    _every?.cancel();
    sync.disable();
    notifyListeners();
  }

  void _startAutoSync() {
    _every?.cancel();
    _every = Timer.periodic(
      const Duration(seconds: 60),
      (_) => unawaited(syncNow()),
    );
  }

  /// می‌فرستد و می‌گیرد. خطا در [SyncEngine.lastError] می‌ماند؛ فقط اگر
  /// [rethrowErrors] باشد پرتاب می‌شود.
  Future<void> syncNow({bool rethrowErrors = false}) async {
    if (!sync.isOn) return;
    _syncing = true;
    notifyListeners();
    try {
      final r = await sync.sync();
      if (r.profileChanged) await _adoptRemoteProfile();
    } on SyncException {
      if (rethrowErrors) rethrow;
    } finally {
      _syncing = false;
      notifyListeners();
    }
  }

  /// تنظیمات کسب‌وکار از دستگاه دیگر رسیده: اگر تازه‌تر است همان را بگذار.
  Future<void> _adoptRemoteProfile() async {
    final raw = ledger.profileJson;
    if (raw == null) return;
    try {
      final remote = BusinessProfile.fromJson(
        (jsonDecode(raw) as Map).cast<String, Object?>(),
      );
      final mine = _profile;
      if (mine == null ||
          (remote.id == mine.id && remote.revision > mine.revision)) {
        await _store.save(remote);
        _profile = remote;
      } else if (remote.revision < mine.revision) {
        // مال ما تازه‌تر است؛ دوباره در صف فرستادن برود
        ledger.profileJson = jsonEncode(mine.toJson());
      }
    } on FormatException {
      // پروفایل خراب از دستگاه دیگر: مال خودمان می‌ماند
    }
  }

  @override
  void dispose() {
    _soon?.cancel();
    _every?.cancel();
    super.dispose();
  }
}

/// دسترسی به [AppController] از هر جای درخت ویجت.
class AppScope extends InheritedNotifier<AppController> {
  const AppScope({
    super.key,
    required AppController controller,
    required super.child,
  }) : super(notifier: controller);

  static AppController of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;
}
