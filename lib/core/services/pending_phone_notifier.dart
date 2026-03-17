import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../main.dart'; // for isBackendAvailable

// ─── Provider ─────────────────────────────────────────────────────────────────

/// Non-auto-dispose: must stay alive for the entire session so GoRouter's
/// refreshListenable is never torn down mid-session.
final pendingPhoneNotifierProvider = Provider<PendingPhoneNotifier>((ref) {
  final notifier = PendingPhoneNotifier();
  if (isBackendAvailable) notifier.init();
  ref.onDispose(notifier.dispose);
  return notifier;
});

// ─── Notifier ─────────────────────────────────────────────────────────────────

class PendingPhoneNotifier extends ChangeNotifier {
  static const _phoneKey  = 'pending_phone';
  static const _expiryKey = 'pending_phone_expiry';

  final FlutterSecureStorage _storage;

  static const _androidOptions = AndroidOptions(encryptedSharedPreferences: true);

  PendingPhoneNotifier({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage(aOptions: _androidOptions);

  String? _pendingPhone;
  String? get pendingPhone => _pendingPhone;

  Future<void> init() async {
    try {
      final phone  = await _storage.read(key: _phoneKey);
      final expiry = await _storage.read(key: _expiryKey);

      if (phone != null && expiry != null) {
        final expiryDate = DateTime.tryParse(expiry);
        if (expiryDate != null && DateTime.now().isBefore(expiryDate)) {
          _pendingPhone = phone;
        } else {
          await _clear();
        }
      }
    } catch (_) {
      // Storage unavailable — treat as no pending phone; GoRouter won't stall.
    } finally {
      notifyListeners();
    }
  }

  Future<void> savePending(String rawDigits) async {
    final expiry =
        DateTime.now().add(const Duration(days: 7)).toIso8601String();
    try {
      await _storage.write(key: _phoneKey,  value: rawDigits);
      await _storage.write(key: _expiryKey, value: expiry);
      _pendingPhone = rawDigits;
    } catch (_) {
      await _clear(); // roll back any partial write
      rethrow;
    }
    notifyListeners();
  }

  Future<void> clearPending() async {
    await _clear();
    notifyListeners();
  }

  Future<void> _clear() async {
    await _storage.delete(key: _phoneKey);
    await _storage.delete(key: _expiryKey);
    _pendingPhone = null;
  }
}
