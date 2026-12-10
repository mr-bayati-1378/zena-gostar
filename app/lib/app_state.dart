/// وضعیت سراسری برنامه: پروفایل کسب‌وکار فعلی.
library;

import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import 'core/business.dart';
import 'core/money.dart';
import 'data/database.dart';
import 'data/profile_store.dart';
import 'ledger/ledger.dart';

class AppController extends ChangeNotifier {
  AppController(this._store, this._profile, this.ledger);

  final ProfileStore _store;
  BusinessProfile? _profile;

  /// [ledger] خالی باشد، دیتابیس در حافظه ساخته می‌شود (برای تست).
  static Future<AppController> load(
    ProfileStore store, {
    Ledger? ledger,
  }) async => AppController(
    store,
    await store.load(),
    ledger ??
        Ledger.open(openLedgerDbInMemory(), deviceId: await store.deviceId()),
  );

  /// دفاتر و انبار این کسب‌وکار.
  final Ledger ledger;

  /// بعد از هر ثبت در دفاتر صدا زده می‌شود تا صفحه‌ها اعداد تازه را نشان دهند.
  void ledgerChanged() => notifyListeners();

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
  Future<void> joinBusiness(BusinessProfile profile) => _set(profile);

  Future<void> update({
    String? name,
    Set<Capability>? capabilities,
    MoneyUnit? unit,
  }) async {
    final p = _profile;
    if (p == null) return;
    await _set(p.copyWith(name: name, capabilities: capabilities, unit: unit));
  }

  Future<void> _set(BusinessProfile p) async {
    await _store.save(p);
    _profile = p;
    notifyListeners();
  }
}

/// دسترسی به [AppController] از هر ویجت: `AppScope.of(context)`.
class AppScope extends InheritedNotifier<AppController> {
  const AppScope({
    super.key,
    required AppController controller,
    required super.child,
  }) : super(notifier: controller);

  static AppController of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;
}
