/// ذخیره پروفایل کسب‌وکار و شناسه دستگاه روی خود دستگاه.
/// (در مرحله ۳ پروفایل به دیتابیس SQLite منتقل می‌شود؛ رابط همین می‌ماند.)
library;

import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../core/business.dart';

abstract class ProfileStore {
  Future<BusinessProfile?> load();
  Future<void> save(BusinessProfile profile);
  Future<void> clear();

  /// شناسه این دستگاه — مال دستگاه است، نه کسب‌وکار؛ برای همگام‌سازی لازم است.
  Future<String> deviceId();
}

class PrefsProfileStore implements ProfileStore {
  PrefsProfileStore(this._prefs);
  final SharedPreferences _prefs;

  static const _kProfile = 'business_profile';
  static const _kDevice = 'device_id';

  static Future<PrefsProfileStore> open() async =>
      PrefsProfileStore(await SharedPreferences.getInstance());

  @override
  Future<BusinessProfile?> load() async {
    final raw = _prefs.getString(_kProfile);
    if (raw == null) return null;
    return BusinessProfile.fromJson(
      (jsonDecode(raw) as Map).cast<String, Object?>(),
    );
  }

  @override
  Future<void> save(BusinessProfile profile) =>
      _prefs.setString(_kProfile, jsonEncode(profile.toJson()));

  @override
  Future<void> clear() => _prefs.remove(_kProfile);

  @override
  Future<String> deviceId() async {
    final existing = _prefs.getString(_kDevice);
    if (existing != null) return existing;
    final id = const Uuid().v4();
    await _prefs.setString(_kDevice, id);
    return id;
  }
}

/// برای تست‌ها.
class MemoryProfileStore implements ProfileStore {
  BusinessProfile? _profile;
  final String _device = const Uuid().v4();

  @override
  Future<BusinessProfile?> load() async => _profile;
  @override
  Future<void> save(BusinessProfile profile) async => _profile = profile;
  @override
  Future<void> clear() async => _profile = null;
  @override
  Future<String> deviceId() async => _device;
}
