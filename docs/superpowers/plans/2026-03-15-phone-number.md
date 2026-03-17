# Phone Number Feature Implementation Plan

> **For agentic workers:** REQUIRED: Use superpowers:subagent-driven-development (if subagents available) or superpowers:executing-plans to implement this plan. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Collect the user's Brazilian phone number during sign-up, persist it securely until first login, redirect the user through a dedicated onboarding screen to sync it with the backend, and allow the phone number to be viewed and edited from the profile page.

**Architecture:** A `PendingPhoneNotifier extends ChangeNotifier` (mirrors the existing `_AuthChangeNotifier`) stores the phone securely in `flutter_secure_storage` with a 7-day TTL. GoRouter merges this notifier into its `refreshListenable` and redirects authenticated users with a pending phone to `/onboarding` — a full-screen page outside the `ShellRoute`. The profile page gains a phone tile and an `_EditPhoneSheet` bottom sheet following the existing `_EditNameSheet` pattern.

**Tech Stack:** Flutter, Riverpod, GoRouter, `flutter_secure_storage` (already in pubspec), `mask_text_input_formatter` (new), `smooth_page_indicator` (new), `mocktail` (already in dev_dependencies), Retrofit/Dio for `PATCH /profile`.

---

## Chunk 1: Infrastructure — Dependencies, PendingPhoneNotifier, UserProfile entity, ProfileNotifier

---

### Task 1: Add new packages to pubspec.yaml

**Files:**
- Modify: `pubspec.yaml`

- [ ] **Step 1.1: Add packages under the UI Components section**

Open `pubspec.yaml`. After the `fl_chart` line, add:

```yaml
  mask_text_input_formatter: ^2.0.0   # Brazilian phone mask
  smooth_page_indicator: ^1.0.0       # Onboarding step dots
```

- [ ] **Step 1.2: Run pub get**

```bash
cd /Users/mac/Desktop/Projects/Moneta/financeapp-flutter
flutter pub get
```

Expected: resolves packages without errors. If version conflicts arise, try `any` instead of pinned versions and re-run.

- [ ] **Step 1.3: Verify packages imported without errors**

```bash
flutter analyze --no-fatal-infos
```

Expected: no new errors.

- [ ] **Step 1.4: Commit**

```bash
git add pubspec.yaml pubspec.lock
git commit -m "chore: add mask_text_input_formatter and smooth_page_indicator"
```

---

### Task 2: Create `PendingPhoneNotifier` (TDD)

**Files:**
- Create: `lib/core/services/pending_phone_notifier.dart`
- Create: `test/core/services/pending_phone_notifier_test.dart`

- [ ] **Step 2.1: Write the failing tests**

Create `test/core/services/pending_phone_notifier_test.dart`:

```dart
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:moneta/core/services/pending_phone_notifier.dart';

class MockSecureStorage extends Mock implements FlutterSecureStorage {}

void main() {
  late MockSecureStorage mockStorage;
  late PendingPhoneNotifier notifier;

  setUp(() {
    mockStorage = MockSecureStorage();
    notifier = PendingPhoneNotifier(storage: mockStorage);
  });

  group('init()', () {
    test('sets pendingPhone when stored phone is valid and not expired', () async {
      final expiry = DateTime.now().add(const Duration(days: 3)).toIso8601String();
      when(() => mockStorage.read(key: 'pending_phone'))
          .thenAnswer((_) async => '11912345678');
      when(() => mockStorage.read(key: 'pending_phone_expiry'))
          .thenAnswer((_) async => expiry);

      await notifier.init();

      expect(notifier.pendingPhone, '11912345678');
    });

    test('clears pendingPhone and storage when TTL is expired', () async {
      final expiry = DateTime.now()
          .subtract(const Duration(days: 1))
          .toIso8601String();
      when(() => mockStorage.read(key: 'pending_phone'))
          .thenAnswer((_) async => '11912345678');
      when(() => mockStorage.read(key: 'pending_phone_expiry'))
          .thenAnswer((_) async => expiry);
      when(() => mockStorage.delete(key: 'pending_phone'))
          .thenAnswer((_) async {});
      when(() => mockStorage.delete(key: 'pending_phone_expiry'))
          .thenAnswer((_) async {});

      await notifier.init();

      expect(notifier.pendingPhone, isNull);
      verify(() => mockStorage.delete(key: 'pending_phone')).called(1);
      verify(() => mockStorage.delete(key: 'pending_phone_expiry')).called(1);
    });

    test('leaves pendingPhone null when nothing is stored', () async {
      when(() => mockStorage.read(key: any(named: 'key')))
          .thenAnswer((_) async => null);

      await notifier.init();

      expect(notifier.pendingPhone, isNull);
    });
  });

  group('savePending()', () {
    test('writes phone and expiry to secure storage and updates cached value',
        () async {
      when(() => mockStorage.write(
              key: any(named: 'key'), value: any(named: 'value')))
          .thenAnswer((_) async {});

      await notifier.savePending('11912345678');

      expect(notifier.pendingPhone, '11912345678');
      verify(() => mockStorage.write(
          key: 'pending_phone', value: '11912345678')).called(1);
      verify(() => mockStorage.write(
          key: 'pending_phone_expiry',
          value: any(named: 'value'))).called(1);
    });
  });

  group('clearPending()', () {
    test('deletes both keys from secure storage and nulls cached value',
        () async {
      when(() => mockStorage.delete(key: any(named: 'key')))
          .thenAnswer((_) async {});
      // seed a value first
      when(() => mockStorage.write(
              key: any(named: 'key'), value: any(named: 'value')))
          .thenAnswer((_) async {});
      await notifier.savePending('11912345678');

      await notifier.clearPending();

      expect(notifier.pendingPhone, isNull);
      verify(() => mockStorage.delete(key: 'pending_phone')).called(1);
      verify(() => mockStorage.delete(key: 'pending_phone_expiry')).called(1);
    });
  });

  group('notifyListeners()', () {
    test('savePending calls notifyListeners', () async {
      int callCount = 0;
      notifier.addListener(() => callCount++);
      when(() => mockStorage.write(
              key: any(named: 'key'), value: any(named: 'value')))
          .thenAnswer((_) async {});

      await notifier.savePending('11912345678');

      expect(callCount, greaterThan(0));
    });

    test('clearPending calls notifyListeners', () async {
      int callCount = 0;
      when(() => mockStorage.delete(key: any(named: 'key')))
          .thenAnswer((_) async {});
      when(() => mockStorage.write(
              key: any(named: 'key'), value: any(named: 'value')))
          .thenAnswer((_) async {});
      await notifier.savePending('11912345678');
      notifier.addListener(() => callCount++);

      await notifier.clearPending();

      expect(callCount, greaterThan(0));
    });
  });
}
```

- [ ] **Step 2.2: Run tests — expect failure (class not found)**

```bash
flutter test test/core/services/pending_phone_notifier_test.dart -v
```

Expected: compilation error — `pending_phone_notifier.dart` does not exist.

- [ ] **Step 2.3: Implement `PendingPhoneNotifier` and its Riverpod provider**

Create `lib/core/services/pending_phone_notifier.dart`.

**Note:** The Riverpod provider is defined here (not in `app_router.dart`) so that `login_page.dart`, `onboarding_page.dart`, and `app_router.dart` can all import it from a single place without any circular dependency.

```dart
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

  PendingPhoneNotifier({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  String? _pendingPhone;
  String? get pendingPhone => _pendingPhone;

  Future<void> init() async {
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
    notifyListeners();
  }

  Future<void> savePending(String rawDigits) async {
    final expiry =
        DateTime.now().add(const Duration(days: 7)).toIso8601String();
    await _storage.write(key: _phoneKey,  value: rawDigits);
    await _storage.write(key: _expiryKey, value: expiry);
    _pendingPhone = rawDigits;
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
```

- [ ] **Step 2.4: Run tests — expect all pass**

```bash
flutter test test/core/services/pending_phone_notifier_test.dart -v
```

Expected: all 7 tests PASS.

- [ ] **Step 2.5: Commit**

```bash
git add lib/core/services/pending_phone_notifier.dart \
        test/core/services/pending_phone_notifier_test.dart
git commit -m "feat: add PendingPhoneNotifier with secure storage and TTL"
```

---

### Task 3: Add `phone` field to `UserProfile` entity

**Files:**
- Modify: `lib/features/profile/domain/entities/user_profile.dart`
- Regenerated (do not edit): `user_profile.freezed.dart`, `user_profile.g.dart`

- [ ] **Step 3.1: Add `phone` field to the Freezed factory**

Open `lib/features/profile/domain/entities/user_profile.dart`.

Change:
```dart
  const factory UserProfile({
    required String id,
    required String userId,
    required String fullName,
    String? avatarUrl,
    required String currency,
    required String timezone,
    String? fcmToken,
    required bool notificationsEnabled,
    @JsonKey(defaultValue: 8) @Default(8) int notificationHour,
    required DateTime createdAt,
    required DateTime updatedAt,
  }) = _UserProfile;
```

To:
```dart
  const factory UserProfile({
    required String id,
    required String userId,
    required String fullName,
    String? avatarUrl,
    required String currency,
    required String timezone,
    String? fcmToken,
    required bool notificationsEnabled,
    @JsonKey(defaultValue: 8) @Default(8) int notificationHour,
    String? phone,
    required DateTime createdAt,
    required DateTime updatedAt,
  }) = _UserProfile;
```

- [ ] **Step 3.2: Regenerate Freezed/JSON files**

```bash
dart run build_runner build --delete-conflicting-outputs
```

Expected: `user_profile.freezed.dart` and `user_profile.g.dart` regenerated with no errors.

- [ ] **Step 3.3: Verify the app still compiles**

```bash
flutter analyze --no-fatal-infos
```

Expected: no errors.

- [ ] **Step 3.4: Commit**

```bash
git add lib/features/profile/domain/entities/user_profile.dart \
        lib/features/profile/domain/entities/user_profile.freezed.dart \
        lib/features/profile/domain/entities/user_profile.g.dart
git commit -m "feat: add phone field to UserProfile entity"
```

---

### Task 4: Add `setPhone()` to `ProfileNotifier`

**Files:**
- Modify: `lib/features/profile/presentation/providers/profile_provider.dart`

- [ ] **Step 4.1: Add `setPhone` helper method**

Open `lib/features/profile/presentation/providers/profile_provider.dart`.

After the `setNotificationHour` method, add:

```dart
  // Phone removal is out of scope; use updateProfile({'phone': null}) directly if needed.
  Future<UserProfile?> setPhone(String phone) async {
    return updateProfile({'phone': phone});
  }
```

**How 409 errors reach the UI:** `updateProfile` already catches all exceptions and stores them in `state = AsyncError(e, st)`. The original `DioException` is preserved inside that `AsyncError`. In `_EditPhoneSheet` (Task 8), we will read `ref.read(profileNotifierProvider).error` and cast it to `DioException` to check for status 409. **No rethrow is needed here** — the error is fully accessible from the provider state.

- [ ] **Step 4.2: Verify compile**

```bash
flutter analyze --no-fatal-infos
```

Expected: no errors.

- [ ] **Step 4.3: Commit**

```bash
git add lib/features/profile/presentation/providers/profile_provider.dart
git commit -m "feat: add setPhone helper to ProfileNotifier"
```

---

## Chunk 2: GoRouter update + OnboardingPage

---

### Task 5: Register `PendingPhoneNotifier` in the router

**Files:**
- Modify: `lib/core/router/app_router.dart`

- [ ] **Step 5.1: Add import for `PendingPhoneNotifier` and its provider**

Open `lib/core/router/app_router.dart`. Add import after the existing imports:

```dart
import '../../core/services/pending_phone_notifier.dart';
```

`pendingPhoneNotifierProvider` is defined in `pending_phone_notifier.dart` (Task 2). No provider definition is needed here — the import is sufficient.

- [ ] **Step 5.2: Update `appRouter` to watch the new notifier**

Inside the `appRouter` function, change:

```dart
  final authNotifier = ref.watch(authChangeNotifierProvider);

  return GoRouter(
    initialLocation: '/',
    refreshListenable: authNotifier,
```

To:

```dart
  final authNotifier    = ref.watch(authChangeNotifierProvider);
  final pendingNotifier = ref.watch(pendingPhoneNotifierProvider);

  return GoRouter(
    initialLocation: '/',
    refreshListenable: Listenable.merge([authNotifier, pendingNotifier]),
```

- [ ] **Step 5.3: Add onboarding redirect to the `redirect` callback**

Inside `redirect`, after the existing auth guards (`if (!isAuth && loc != '/login')` and `if (isAuth && loc == '/login')`), add:

```dart
      // Onboarding: redirect authenticated users with a pending phone
      if (isAuth && loc != '/onboarding' && pendingNotifier.pendingPhone != null) {
        return '/onboarding';
      }
      if (loc == '/onboarding') return null; // loop guard
```

The full `redirect` callback should read:

```dart
    redirect: (context, state) {
      if (!isBackendAvailable) return null;

      if (authNotifier.lastEvent == AuthChangeEvent.passwordRecovery) {
        return '/reset-password';
      }

      final session = Supabase.instance.client.auth.currentSession;
      final isAuth  = session != null;
      final loc     = state.matchedLocation;

      if (loc == '/reset-password') return null;

      if (!isAuth && loc != '/login') return '/login';
      if (isAuth  && loc == '/login') return '/';

      // Onboarding guard
      if (isAuth && loc != '/onboarding' && pendingNotifier.pendingPhone != null) {
        return '/onboarding';
      }
      if (loc == '/onboarding') return null;

      return null;
    },
```

- [ ] **Step 5.4: Add the `/onboarding` route**

Inside `routes`, after the `GoRoute(path: '/reset-password', ...)` line, add:

```dart
      GoRoute(path: '/onboarding', builder: (_, __) => const OnboardingPage()),
```

Also add the import for `OnboardingPage` at the top of the file:

```dart
import '../../features/onboarding/presentation/pages/onboarding_page.dart';
```

- [ ] **Step 5.5: Verify compile**

```bash
flutter analyze --no-fatal-infos
```

Expected: no errors. (OnboardingPage class not found yet is OK — address it next task.)

- [ ] **Step 5.6: Commit**

```bash
git add lib/core/router/app_router.dart
git commit -m "feat: add pending phone redirect to GoRouter"
```

---

### Task 6: Create `OnboardingPage`

**Files:**
- Create: `lib/features/onboarding/presentation/pages/onboarding_page.dart`

- [ ] **Step 6.1: Create the file with full implementation**

Create `lib/features/onboarding/presentation/pages/onboarding_page.dart`:

```dart
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mask_text_input_formatter/mask_text_input_formatter.dart';
import 'package:smooth_page_indicator/smooth_page_indicator.dart';

import '../../../../core/services/pending_phone_notifier.dart';
import '../../../profile/presentation/providers/profile_provider.dart';

// ─── Page ─────────────────────────────────────────────────────────────────────

class OnboardingPage extends ConsumerStatefulWidget {
  const OnboardingPage({super.key});

  @override
  ConsumerState<OnboardingPage> createState() => _OnboardingPageState();
}

class _OnboardingPageState extends ConsumerState<OnboardingPage> {
  final _pageController = PageController();
  int _currentStep = 0;

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final steps = <Widget>[
      _PhoneStep(
        onContinue: _handleContinue,
        onSkip: _handleSkip,
      ),
      // Future steps: add here
    ];

    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color(0xFF071A0E),
              Color(0xFF0A1628),
              Color(0xFF0D0D1A),
            ],
            stops: [0.0, 0.5, 1.0],
          ),
        ),
        child: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: PageView(
                  controller: _pageController,
                  physics: const NeverScrollableScrollPhysics(),
                  children: steps,
                ),
              ),
              if (steps.length > 1) ...[
                SmoothPageIndicator(
                  controller: _pageController,
                  count: steps.length,
                  effect: const WormEffect(
                    activeDotColor: Color(0xFF4CAF50),
                    dotColor: Colors.white24,
                    dotHeight: 8,
                    dotWidth: 8,
                  ),
                ),
                const SizedBox(height: 32),
              ],
            ],
          ),
        ),
      ),
    );
  }

  // Returns true if the phone was saved successfully.
  Future<bool> _handleContinue(String rawDigits) async {
    final updated = await ref
        .read(profileNotifierProvider.notifier)
        .setPhone(rawDigits);

    if (updated == null) return false; // error handled by the step widget

    await ref.read(pendingPhoneNotifierProvider).clearPending();
    if (mounted) context.go('/');
    return true;
  }

  Future<void> _handleSkip() async {
    await ref.read(pendingPhoneNotifierProvider).clearPending();
    if (mounted) context.go('/');
  }
}

// ─── Phone step ───────────────────────────────────────────────────────────────

class _PhoneStep extends ConsumerStatefulWidget {
  final Future<bool> Function(String rawDigits) onContinue;
  final Future<void> Function() onSkip;

  const _PhoneStep({required this.onContinue, required this.onSkip});

  @override
  ConsumerState<_PhoneStep> createState() => _PhoneStepState();
}

class _PhoneStepState extends ConsumerState<_PhoneStep> {
  final _phoneController = TextEditingController();
  final _phoneMask = MaskTextInputFormatter(
    mask: '(##) #####-####',
    filter: {'#': RegExp(r'[0-9]')},
  );
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final pending = ref.read(pendingPhoneNotifierProvider).pendingPhone;
    if (pending != null) {
      _phoneController.text = _applyMask(pending);
    }
  }

  @override
  void dispose() {
    _phoneController.dispose();
    super.dispose();
  }

  // Converts raw digits "11912345678" → "(11) 91234-5678" for pre-fill.
  String _applyMask(String digits) {
    if (digits.length == 11) {
      return '(${digits.substring(0, 2)}) '
          '${digits.substring(2, 7)}-'
          '${digits.substring(7)}';
    }
    return digits;
  }

  Future<void> _continue() async {
    final rawDigits = _phoneMask.getUnmaskedText();

    if (_phoneController.text.trim().isEmpty) {
      setState(() => _error = 'Informe seu número de telefone.');
      return;
    }
    if (rawDigits.length < 11) {
      setState(() => _error = 'Número de telefone incompleto.');
      return;
    }

    setState(() { _loading = true; _error = null; });
    final success = await widget.onContinue(rawDigits);
    if (mounted && !success) {
      setState(() {
        _loading = false;
        _error = 'Erro ao salvar. Tente novamente.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 32),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Icon
          Center(
            child: Container(
              width: 84,
              height: 84,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: const Color(0xFF25D366).withOpacity(0.15),
                border: Border.all(
                  color: const Color(0xFF25D366).withOpacity(0.4),
                  width: 2,
                ),
              ),
              child: const Icon(
                Icons.whatsapp_rounded,
                size: 42,
                color: Color(0xFF25D366),
              ),
            ),
          ),
          const SizedBox(height: 28),

          // Title
          const Text(
            'Conecte seu WhatsApp',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 26,
              fontWeight: FontWeight.w800,
              color: Colors.white,
              letterSpacing: -0.8,
            ),
          ),
          const SizedBox(height: 12),

          // Subtitle
          Text(
            'Seu número será usado pelo assistente financeiro Moneta no WhatsApp. Você receberá insights e poderá registrar gastos por lá.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 14,
              color: Colors.white.withOpacity(0.55),
              height: 1.6,
            ),
          ),
          const SizedBox(height: 36),

          // Phone field
          TextField(
            controller: _phoneController,
            keyboardType: TextInputType.phone,
            inputFormatters: [_phoneMask],
            style: const TextStyle(color: Colors.white, fontSize: 16),
            decoration: InputDecoration(
              labelText: 'Telefone (WhatsApp)',
              labelStyle:
                  TextStyle(color: Colors.white.withOpacity(0.45), fontSize: 14),
              prefixIcon: const Icon(Icons.phone_outlined,
                  color: Colors.white38, size: 20),
              filled: true,
              fillColor: Colors.white.withOpacity(0.07),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide:
                    BorderSide(color: Colors.white.withOpacity(0.12)),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide:
                    BorderSide(color: Colors.white.withOpacity(0.12)),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide:
                    const BorderSide(color: Color(0xFF4CAF50), width: 2),
              ),
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 18, vertical: 17),
            ),
          ),

          // Error banner
          if (_error != null) ...[
            const SizedBox(height: 12),
            Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              decoration: BoxDecoration(
                color: const Color(0xFFFF4444).withOpacity(0.12),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                    color: const Color(0xFFFF4444).withOpacity(0.3)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.error_outline_rounded,
                      color: Color(0xFFFF4444), size: 18),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _error!,
                      style: const TextStyle(
                          color: Color(0xFFFF4444),
                          fontSize: 13,
                          fontWeight: FontWeight.w500),
                    ),
                  ),
                ],
              ),
            ),
          ],

          const SizedBox(height: 24),

          // Continue button
          GestureDetector(
            onTap: _loading ? null : _continue,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              height: 52,
              decoration: BoxDecoration(
                gradient: _loading
                    ? null
                    : const LinearGradient(
                        colors: [Color(0xFF43A047), Color(0xFF1B5E20)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                color: _loading ? Colors.white12 : null,
                borderRadius: BorderRadius.circular(14),
                boxShadow: _loading
                    ? []
                    : [
                        BoxShadow(
                          color: const Color(0xFF4CAF50).withOpacity(0.35),
                          blurRadius: 16,
                          offset: const Offset(0, 6),
                        ),
                      ],
              ),
              child: Center(
                child: _loading
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                            color: Colors.white, strokeWidth: 2.5),
                      )
                    : const Text(
                        'Continuar',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.3,
                        ),
                      ),
              ),
            ),
          ),

          const SizedBox(height: 16),

          // Skip link
          GestureDetector(
            onTap: _loading ? null : widget.onSkip,
            child: Center(
              child: Text(
                'Pular por agora',
                style: TextStyle(
                  color: Colors.white.withOpacity(0.4),
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
```

- [ ] **Step 6.2: Verify the full app compiles**

```bash
flutter analyze --no-fatal-infos
```

Expected: no errors.

- [ ] **Step 6.3: Commit**

```bash
git add lib/features/onboarding/presentation/pages/onboarding_page.dart \
        lib/core/router/app_router.dart
git commit -m "feat: add OnboardingPage and GoRouter redirect for pending phone"
```

---

## Chunk 3: Sign-up form + Profile page

---

### Task 7: Add phone field to sign-up form (`login_page.dart`)

**Files:**
- Modify: `lib/features/auth/presentation/pages/login_page.dart`

The sign-up flow in this file:
- `_signUp()` is called when the "Criar conta" tab is active
- We add a required phone field visible only on the "Criar conta" tab
- We add validation before calling `Supabase.signUp()`
- On success, we call `PendingPhoneNotifier.savePending(rawDigits)`

- [ ] **Step 7.1: Add import for mask formatter and `PendingPhoneNotifier` provider**

Open `lib/features/auth/presentation/pages/login_page.dart`. Add at the top, after existing imports:

```dart
import 'package:mask_text_input_formatter/mask_text_input_formatter.dart';
import '../../../../core/services/pending_phone_notifier.dart';
```

- [ ] **Step 7.2: Add phone controller and mask to `_LoginPageState` fields**

In `_LoginPageState`, after the existing field declarations, add:

```dart
  final _phoneController = TextEditingController();
  final _phoneMask = MaskTextInputFormatter(
    mask: '(##) #####-####',
    filter: {'#': RegExp(r'[0-9]')},
  );
```

- [ ] **Step 7.3: Dispose the phone controller**

In the `dispose()` method, add before `super.dispose()`:

```dart
    _phoneController.dispose();
```

- [ ] **Step 7.4: Add phone field to the form card (sign-up tab only)**

In `_buildFormCard`, after the password field block and before the `// ── Esqueci minha senha` block, add:

```dart
          // Phone — only shown in sign-up tab
          if (_isSignUp) ...[
            const SizedBox(height: 14),
            _buildTextField(
              controller: _phoneController,
              label: 'Telefone (WhatsApp)',
              icon: Icons.phone_outlined,
              keyboardType: TextInputType.phone,
              inputFormatters: [_phoneMask],
            ),
          ],
```

- [ ] **Step 7.5: Add `inputFormatters` parameter to `_buildTextField`**

In `_buildTextField`, add the parameter and wire it into `TextField`:

Change the method signature from:
```dart
  Widget _buildTextField({
    required TextEditingController controller,
    required String label,
    required IconData icon,
    TextInputType? keyboardType,
    bool obscureText = false,
    Widget? suffix,
  }) {
    return TextField(
      controller: controller,
      keyboardType: keyboardType,
      obscureText: obscureText,
```

To:
```dart
  Widget _buildTextField({
    required TextEditingController controller,
    required String label,
    required IconData icon,
    TextInputType? keyboardType,
    bool obscureText = false,
    Widget? suffix,
    List<TextInputFormatter>? inputFormatters,
  }) {
    return TextField(
      controller: controller,
      keyboardType: keyboardType,
      obscureText: obscureText,
      inputFormatters: inputFormatters,
```

Also add the missing import at the top of the file:
```dart
import 'package:flutter/services.dart';
```

- [ ] **Step 7.6: Add phone validation and `savePending` call to `_signUp()`**

In `_signUp()`, after the existing password validation block and before `setState(() { _loading = true; ... })`, add:

```dart
    final rawPhone = _phoneMask.getUnmaskedText();
    if (_phoneController.text.trim().isEmpty) {
      setState(() => _error = 'Informe seu número de telefone.');
      return;
    }
    if (rawPhone.length < 11) {
      setState(() => _error = 'Número de telefone incompleto.');
      return;
    }
```

After `await Supabase.instance.client.auth.signUp(...)` succeeds (before the `setState(() => _success = ...)` line), add:

```dart
      await ref.read(pendingPhoneNotifierProvider).savePending(rawPhone);
```

The updated `_signUp()` method will read:
```dart
  Future<void> _signUp() async {
    final email    = _emailController.text.trim();
    final password = _passwordController.text;
    final rawPhone = _phoneMask.getUnmaskedText();

    if (email.isEmpty || !email.contains('@')) {
      setState(() => _error = 'Informe um e-mail válido.');
      return;
    }
    if (password.length < 6) {
      setState(() => _error = 'A senha deve ter pelo menos 6 caracteres.');
      return;
    }
    if (_phoneController.text.trim().isEmpty) {
      setState(() => _error = 'Informe seu número de telefone.');
      return;
    }
    if (rawPhone.length < 11) {
      setState(() => _error = 'Número de telefone incompleto.');
      return;
    }

    setState(() { _loading = true; _error = null; _success = null; });
    try {
      await Supabase.instance.client.auth.signUp(
        email: email,
        password: password,
        emailRedirectTo: 'moneta://login-callback',
      );
      await ref.read(pendingPhoneNotifierProvider).savePending(rawPhone);
      setState(() => _success = 'Verifique seu e-mail para confirmar o cadastro.');
    } on AuthException catch (e) {
      setState(() => _error = e.message);
    } catch (e) {
      setState(() => _error = 'Erro ao criar conta. Tente novamente.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }
```

- [ ] **Step 7.7: Clear phone field when switching to "Entrar" tab**

When the user switches tabs, clear the phone field and error. In the tab selector buttons, the `onTap` for "Entrar" already calls:
```dart
setState(() { _isSignUp = false; _error = null; _success = null; })
```

Add `_phoneController.clear()` to that callback:
```dart
onTap: () => setState(() {
  _isSignUp = false;
  _error = null;
  _success = null;
  _phoneController.clear();
  _phoneMask.clear();
}),
```

- [ ] **Step 7.8: Verify compile**

```bash
flutter analyze --no-fatal-infos
```

Expected: no errors.

- [ ] **Step 7.9: Commit**

```bash
git add lib/features/auth/presentation/pages/login_page.dart
git commit -m "feat: add required phone field to sign-up form"
```

---

### Task 8: Add phone tile and `_EditPhoneSheet` to `ProfilePage`

**Files:**
- Modify: `lib/features/profile/presentation/pages/profile_page.dart`

The profile page uses `profileProvider` (async) to load the user profile. We add a tile in the "Conta" section that shows the phone or "Não cadastrado", and a bottom sheet to edit it.

- [ ] **Step 8.1: Add phone tile import for mask formatter**

Open `lib/features/profile/presentation/pages/profile_page.dart`. Add import:

```dart
import 'package:mask_text_input_formatter/mask_text_input_formatter.dart';
import 'package:flutter/services.dart';
```

- [ ] **Step 8.2: Add `_formatPhone` helper method to `_ProfilePageState`**

In `_ProfilePageState`, after the existing `_cap` static method, add:

```dart
  static String? _formatPhone(String? raw) {
    if (raw == null || raw.length != 11) return raw;
    return '(${raw.substring(0, 2)}) ${raw.substring(2, 7)}-${raw.substring(7)}';
  }
```

- [ ] **Step 8.3: Add phone tile to the "Conta" section**

The "Conta" section is a `_SettingsCard` with children. Currently:
```dart
_SettingsTile(... 'Nome exibido' ...),
_Divider(isDark: isDark),
_SettingsTile(... 'E-mail' ...),
_Divider(isDark: isDark),
_SettingsTile(... 'Alterar senha' ...),
```

The phone tile must consume `profileProvider`. Change the "Conta" `_SettingsCard` to use a `Consumer`:

Replace the existing "Conta" `_SettingsCard` block with:

```dart
                  _SettingsCard(
                    isDark: isDark,
                    children: [
                      _SettingsTile(
                        icon: Icons.badge_outlined,
                        iconColor: AppTheme.incomeColor,
                        label: 'Nome exibido',
                        trailing: Text(
                          _displayName,
                          style: TextStyle(
                            fontSize: 13,
                            color: isDark ? Colors.white54 : Colors.grey.shade500,
                          ),
                        ),
                        showArrow: true,
                        onTap: () => _openEditName(context),
                      ),
                      _Divider(isDark: isDark),
                      _SettingsTile(
                        icon: Icons.email_outlined,
                        iconColor: const Color(0xFF29B6F6),
                        label: 'E-mail',
                        trailing: Text(
                          _email,
                          style: TextStyle(
                            fontSize: 13,
                            color: isDark ? Colors.white54 : Colors.grey.shade500,
                          ),
                        ),
                      ),
                      _Divider(isDark: isDark),
                      _PhoneTile(isDark: isDark),
                      _Divider(isDark: isDark),
                      _SettingsTile(
                        icon: Icons.lock_outline_rounded,
                        iconColor: const Color(0xFF7E57C2),
                        label: 'Alterar senha',
                        showArrow: !_sendingReset,
                        trailing: _sendingReset
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : null,
                        onTap: () => _sendPasswordReset(context),
                      ),
                    ],
                  ),
```

- [ ] **Step 8.4: Add `_PhoneTile` widget at the bottom of the file**

After the `_Divider` widget class, add:

```dart
// ─── Phone tile ───────────────────────────────────────────────────────────────

class _PhoneTile extends ConsumerWidget {
  final bool isDark;
  const _PhoneTile({required this.isDark});

  static String? _formatPhone(String? raw) {
    if (raw == null || raw.length != 11) return raw;
    return '(${raw.substring(0, 2)}) ${raw.substring(2, 7)}-${raw.substring(7)}';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profileAsync = ref.watch(profileProvider);
    final phone = profileAsync.valueOrNull?.phone;
    final formatted = _formatPhone(phone);
    final isLoading = ref.watch(profileNotifierProvider).isLoading;

    return _SettingsTile(
      icon: Icons.phone_outlined,
      iconColor: const Color(0xFF4CAF50),
      label: 'Telefone',
      showArrow: !isLoading,
      trailing: isLoading
          ? const SizedBox(
              width: 18, height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Text(
              formatted ?? 'Não cadastrado',
              style: TextStyle(
                fontSize: 13,
                color: formatted != null
                    ? (isDark ? Colors.white54 : Colors.grey.shade500)
                    : (isDark ? Colors.white30 : Colors.grey.shade400),
              ),
            ),
      onTap: isLoading
          ? null
          : () async {
              final controller = TextEditingController(
                text: formatted ?? '',
              );
              await showModalBottomSheet<void>(
                context: context,
                isScrollControlled: true,
                useSafeArea: true,
                backgroundColor: Colors.transparent,
                builder: (_) => _EditPhoneSheet(controller: controller),
              );
            },
    );
  }
}
```

- [ ] **Step 8.5: Add `_EditPhoneSheet` widget at the bottom of the file**

First, add the Dio import at the top of `profile_page.dart` alongside the existing imports:

```dart
import 'package:dio/dio.dart';
```

After `_PhoneTile`, add:

```dart
// ─── Edit Phone Sheet ─────────────────────────────────────────────────────────

class _EditPhoneSheet extends ConsumerStatefulWidget {
  final TextEditingController controller;
  const _EditPhoneSheet({required this.controller});

  @override
  ConsumerState<_EditPhoneSheet> createState() => _EditPhoneSheetState();
}

class _EditPhoneSheetState extends ConsumerState<_EditPhoneSheet> {
  late final MaskTextInputFormatter _phoneMask;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    // initialText seeds the formatter's internal state so getUnmaskedText()
    // returns the correct digits even if the user taps "Salvar" without editing.
    _phoneMask = MaskTextInputFormatter(
      mask: '(##) #####-####',
      filter: {'#': RegExp(r'[0-9]')},
      initialText: widget.controller.text,
    );
  }

  Future<void> _save(BuildContext context) async {
    final rawDigits = _phoneMask.getUnmaskedText();

    if (widget.controller.text.trim().isEmpty) {
      AppFeedback.showError(context, 'Informe seu número de telefone.');
      return;
    }
    if (rawDigits.length < 11) {
      AppFeedback.showError(context, 'Número de telefone incompleto.');
      return;
    }

    setState(() => _saving = true);
    final updated =
        await ref.read(profileNotifierProvider.notifier).setPhone(rawDigits);
    if (!mounted) return;

    if (updated == null) {
      setState(() => _saving = false);
      // updateProfile stores the original exception in AsyncError — read it here.
      final error = ref.read(profileNotifierProvider).error;
      final is409 = error is DioException &&
          error.response?.statusCode == 409;
      AppFeedback.showError(
        context,
        is409
            ? 'Número já cadastrado em outra conta.'
            : 'Erro ao salvar. Tente novamente.',
      );
      return;
    }

    Navigator.of(context).pop();
    AppFeedback.showSuccess(context, 'Telefone atualizado!');
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF171720) : Colors.white,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        ),
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Handle
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: isDark ? Colors.white24 : Colors.grey.shade300,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 20),

            const Text(
              'Telefone (WhatsApp)',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 6),
            Text(
              'Usado pelo assistente financeiro via WhatsApp.',
              style: TextStyle(
                fontSize: 13,
                color: isDark ? Colors.white54 : Colors.grey.shade500,
              ),
            ),
            const SizedBox(height: 20),

            TextField(
              controller: widget.controller,
              keyboardType: TextInputType.phone,
              inputFormatters: [_phoneMask],
              autofocus: true,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500),
              decoration: InputDecoration(
                hintText: '(11) 91234-5678',
                prefixIcon: const Icon(Icons.phone_outlined, size: 20),
                filled: true,
                fillColor: isDark
                    ? const Color(0xFF0D0D0F)
                    : Colors.grey.shade50,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide.none,
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: const BorderSide(
                    color: AppTheme.incomeColor,
                    width: 1.5,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 20),

            GestureDetector(
              onTap: _saving ? null : () => _save(context),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                width: double.infinity,
                height: 52,
                decoration: BoxDecoration(
                  gradient: _saving
                      ? null
                      : const LinearGradient(
                          colors: [Color(0xFF1B6B45), Color(0xFF1A3A5C)],
                        ),
                  color: _saving ? Colors.grey.shade200 : null,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Center(
                  child: _saving
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text(
                          'Salvar',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
```

**Note on 409 detection:** `updateProfile` stores the original `DioException` in `AsyncError(e, st)`. The sheet reads it via `ref.read(profileNotifierProvider).error` and casts to `DioException` (imported from `package:dio/dio.dart`) to check `.response?.statusCode == 409`. This is already reflected in the code above.

- [ ] **Step 8.6: Verify compile**

```bash
flutter analyze --no-fatal-infos
```

Expected: no errors.

- [ ] **Step 8.7: Commit**

```bash
git add lib/features/profile/presentation/pages/profile_page.dart
git commit -m "feat: add phone tile and edit sheet to ProfilePage"
```

---

### Task 9: Final verification

- [ ] **Step 9.1: Run all tests**

```bash
flutter test -v
```

Expected: all tests pass, including the new `pending_phone_notifier_test.dart`.

- [ ] **Step 9.2: Run full analysis**

```bash
flutter analyze --no-fatal-infos
```

Expected: no errors, no warnings.

- [ ] **Step 9.3: Manual smoke test — sign-up flow**

1. Open the app on a device or emulator.
2. Tap "Criar conta".
3. Verify the phone field appears below the password field.
4. Try to submit without phone — expect "Informe seu número de telefone."
5. Enter a partial number — expect "Número de telefone incompleto."
6. Enter a valid number (e.g. `(11) 91234-5678`) and submit with valid email/password.
7. Check that the success message appears.
8. After confirming email and logging in, verify the `/onboarding` screen appears pre-filled with the saved number.
9. Tap "Continuar" — verify profile phone is saved and app navigates to `/`.
10. Navigate to Profile → "Conta" → verify phone tile shows the saved number.

- [ ] **Step 9.4: Manual smoke test — profile edit**

1. Tap the phone tile on the profile page.
2. Verify the bottom sheet opens with the current number pre-filled.
3. Edit the number and tap "Salvar".
4. Verify the tile updates with the new number and a success toast appears.

- [ ] **Step 9.5: Manual smoke test — "Pular por agora"**

1. Sign up a new account with a phone number.
2. After email confirmation and login, tap "Pular por agora" on the onboarding screen.
3. Verify the app navigates to `/`.
4. Verify the onboarding screen does NOT appear again on next app open.
5. Navigate to Profile → phone tile shows "Não cadastrado".

- [ ] **Step 9.6: Final commit**

```bash
git add -A
git commit -m "feat: phone number collection — sign-up, onboarding, profile"
```
