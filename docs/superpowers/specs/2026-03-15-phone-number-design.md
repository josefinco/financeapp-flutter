# Phone Number Feature — Design Spec

**Date:** 2026-03-15
**Status:** Approved
**Scope:** financeapp-flutter (frontend only — backend already supports the `phone` field)

---

## Overview

Add phone number collection and management to the Moneta Flutter app. The phone number is used by the WhatsApp bot to link conversations to user accounts. This feature has two entry points:

1. **Sign-up form** — required field collected during registration, persisted securely until the user's first login.
2. **Profile page** — read/update the phone number for already-logged-in users via a bottom sheet.

---

## Background & Context

- The backend `UserProfile` model already has `phone: String | None` (nullable, unique, max 20 chars).
- `GET /profile` already returns `phone` and `PATCH /profile` already accepts `phone`. **No backend changes required.**
- The backend auto-creates `UserProfile` with `full_name="Usuário"` on first authenticated request (`deps.py`). No full name collection is needed at sign-up.
- The Flutter `UserProfile` entity is missing the `phone` field — this must be added and code-regenerated.
- Sign-up uses Supabase Auth (`signUp()`), which requires email confirmation before the first login. Because the user is unauthenticated at sign-up time, the phone cannot be sent to the backend immediately — it must be stored temporarily in secure local storage.

---

## Architecture

### Approach Selected: GoRouter redirect with `PendingPhoneNotifier`

The `app_router.dart` already has a synchronous `redirect` function and a `refreshListenable` (`_AuthChangeNotifier`). GoRouter's `redirect` is synchronous and cannot `await` async calls directly.

**Solution:** introduce `PendingPhoneNotifier extends ChangeNotifier` — the same pattern as the existing `_AuthChangeNotifier`. On `init()`, the notifier reads `flutter_secure_storage` asynchronously and caches the result. The GoRouter uses `Listenable.merge([authNotifier, pendingPhoneNotifier])` as its `refreshListenable`. The `redirect` function reads `pendingPhoneNotifier.pendingPhone` synchronously from the cached value.

```
sign-up
  └─ validate phone → PendingPhoneNotifier.savePending(phone, expiry) → signUp()
  └─ show "check your email"

email confirmed → login
  └─ authNotifier fires → GoRouter re-evaluates redirect
  └─ pendingPhoneNotifier.pendingPhone != null → redirect to /onboarding

/onboarding (outside ShellRoute)
  └─ "Continuar": validate → PATCH /profile → clearPending() → go('/')
  └─ "Pular": clearPending() → go('/')
```

The guard `if (loc == '/onboarding') return null;` prevents infinite redirect loops.

---

## Components

### 1. `PendingPhoneNotifier` (new — mirrors `_AuthChangeNotifier`)

A `ChangeNotifier` that wraps `flutter_secure_storage` (already in `pubspec.yaml`). Exposes a synchronous cached value for use in the GoRouter redirect.

```dart
class PendingPhoneNotifier extends ChangeNotifier {
  String? _pendingPhone;
  String? get pendingPhone => _pendingPhone;

  Future<void> init() async {
    final storage = const FlutterSecureStorage();
    final phone   = await storage.read(key: 'pending_phone');
    final expiry  = await storage.read(key: 'pending_phone_expiry');

    if (phone != null && expiry != null) {
      final expiryDate = DateTime.tryParse(expiry);
      if (expiryDate != null && DateTime.now().isBefore(expiryDate)) {
        _pendingPhone = phone;
      } else {
        // Expired — clean up silently
        await _clear();
      }
    }
    notifyListeners();
  }

  Future<void> savePending(String rawDigits) async {
    final storage = const FlutterSecureStorage();
    final expiry  = DateTime.now().add(const Duration(days: 7)).toIso8601String();
    await storage.write(key: 'pending_phone', value: rawDigits);
    await storage.write(key: 'pending_phone_expiry', value: expiry);
    _pendingPhone = rawDigits;
    notifyListeners();
  }

  Future<void> clearPending() async {
    await _clear();
    notifyListeners();
  }

  Future<void> _clear() async {
    final storage = const FlutterSecureStorage();
    await storage.delete(key: 'pending_phone');
    await storage.delete(key: 'pending_phone_expiry');
    _pendingPhone = null;
  }
}
```

**TTL:** 7 days. If the user signs up but never confirms their email within 7 days, the stored phone is silently discarded on the next app open.

**Privacy:** `flutter_secure_storage` uses Keychain (iOS) and EncryptedSharedPreferences (Android). This is consistent with how the project already stores biometric credentials (`BiometricService`).

**Note:** `shared_preferences` is NOT used or added. `flutter_secure_storage` already in `pubspec.yaml` is the correct choice for PII.

**Provider lifetime:** `pendingPhoneNotifierProvider` must be a plain non-auto-dispose `Provider` (not `@riverpod` with default auto-dispose), exactly like `authChangeNotifierProvider`. Using auto-dispose would allow GoRouter to tear down and recreate the router mid-session when the provider loses its last listener, causing lost navigation state and spurious redirect re-evaluations.

---

### 2. GoRouter update (`app_router.dart`)

Add `pendingPhoneNotifier` provider (same pattern as `authChangeNotifierProvider`):

```dart
final pendingPhoneNotifierProvider = Provider<PendingPhoneNotifier>((ref) {
  final notifier = PendingPhoneNotifier();
  if (isBackendAvailable) notifier.init();
  ref.onDispose(notifier.dispose);
  return notifier;
});
```

Update `appRouter`:
```dart
final authNotifier   = ref.watch(authChangeNotifierProvider);
final pendingNotifier = ref.watch(pendingPhoneNotifierProvider);

return GoRouter(
  refreshListenable: Listenable.merge([authNotifier, pendingNotifier]),
  redirect: (context, state) {
    if (!isBackendAvailable) return null;               // demo mode: skip all guards
    // ... existing password recovery check ...
    // ... existing auth guard ...

    // Onboarding guard — must come after auth check
    final loc = state.matchedLocation;
    if (isAuth && loc != '/onboarding' && pendingNotifier.pendingPhone != null) {
      return '/onboarding';
    }
    if (loc == '/onboarding') return null;              // infinite-loop guard

    return null;
  },
  routes: [
    // ... existing routes ...
    GoRoute(path: '/onboarding', builder: (_, __) => const OnboardingPage()),
  ],
);
```

**Demo mode:** the guard is inside `if (!isBackendAvailable) return null;`, so demo mode is fully unaffected.

---

### 3. `UserProfile` entity update

Add `phone` field to the Freezed entity:

```dart
String? phone,
```

Run `dart run build_runner build --delete-conflicting-outputs` to regenerate `.freezed.dart` and `.g.dart`.

---

### 4. Phone input field + mask

Use `mask_text_input_formatter` (new dependency) with mask `(##) #####-####`.

- `keyboardType: TextInputType.phone`
- Label: `"Telefone (WhatsApp)"`
- Icon: `Icons.phone_outlined`
- **Validation:** field must be non-empty and fully filled (15 chars with mask = 11 digits)
- **Justification for 15-char rule:** the WhatsApp bot requires a mobile number. Brazilian landline numbers (`(##) ####-####`, 14 chars) are intentionally rejected. This is documented behavior.
- Raw digits stored and sent to backend (11 digits, e.g. `"11912345678"` — fits within the backend's `max_length=20`).

---

### 5. Sign-up form (`login_page.dart`)

A third input field appears below "Senha" **only** when the "Criar conta" tab is active:

```
[ E-mail          ]
[ Senha           ]
[ Telefone (WhatsApp) ]   ← new, required
```

**Validation added to `_signUp()` (before calling Supabase):**
```
phone empty       → "Informe seu número de telefone."
phone incomplete  → "Número de telefone incompleto."
```

**After `Supabase.signUp()` succeeds (and only on success):**
```dart
await ref.read(pendingPhoneNotifierProvider).savePending(rawDigits);
// existing success message displayed as before
```

If `signUp()` throws (e.g. `AuthException` for duplicate email), the phone is **not** saved.

---

### 6. `OnboardingPage` (`lib/features/onboarding/presentation/pages/onboarding_page.dart`)

A full-screen `ConsumerStatefulWidget` — outside `ShellRoute` (no bottom nav).

**Structure (expandable for future steps):**
```dart
int _currentStep = 0;
final List<Widget Function(BuildContext)> _steps = [
  (ctx) => _PhoneStep(ctx),
  // Future: (ctx) => _FeatureShowcaseStep(ctx),
];
```

`smooth_page_indicator` dots are shown only when `_steps.length > 1`.

**Current step — phone confirmation:**

Layout:
```
┌──────────────────────────────────┐
│  [WhatsApp icon — green]         │
│                                  │
│  Conecte seu WhatsApp            │
│  Use o assistente financeiro     │
│  Moneta direto no WhatsApp.      │
│                                  │
│  [ (11) 91234-5678           ]   │  ← pre-filled, editable
│                                  │
│  [inline error banner]           │  ← only on error
│                                  │
│  [ Continuar ──────────────── ]  │
│                                  │
│       Pular por agora            │
└──────────────────────────────────┘
```

**Sign-up → onboarding timing:**
`savePending()` is called immediately after `signUp()` succeeds (before email confirmation). The redirect to `/onboarding` only fires once `isAuth == true`, which happens after the user clicks the confirmation link and the deep-link handler establishes a session. The 7-day TTL bridges this gap by design — the pending phone persists across the confirmation delay. The developer must not expect `/onboarding` to appear immediately after sign-up.

**"Continuar":**
1. Validate phone (non-empty, 15 chars with mask)
2. `ProfileNotifier.setPhone(rawDigits)` — calls `PATCH /profile`
3. On success: `pendingPhoneNotifier.clearPending()` → `context.go('/')`
4. On error: show inline error banner; button re-enabled (user can retry or skip)

**"Pular por agora":**
1. `pendingPhoneNotifier.clearPending()`
2. `context.go('/')`

The skip option ensures the user is never blocked from the app even if the API is unavailable.

---

### 7. Profile page — phone tile (`profile_page.dart`)

New tile added in the "Conta" section between "E-mail" and "Alterar senha". The tile reads from `profileProvider`.

```dart
_SettingsTile(
  icon: Icons.phone_outlined,
  iconColor: const Color(0xFF4CAF50),
  label: 'Telefone',
  trailing: Text(
    _formatPhone(profile?.phone) ?? 'Não cadastrado',
    style: TextStyle(
      fontSize: 13,
      color: profile?.phone != null
          ? (isDark ? Colors.white54 : Colors.grey.shade500)
          : (isDark ? Colors.white30 : Colors.grey.shade400),
    ),
  ),
  showArrow: true,
  onTap: () => _openEditPhone(context, profile?.phone),
),
```

`_formatPhone(String? raw)`: converts `"11912345678"` → `"(11) 91234-5678"` for display.

---

### 8. `_EditPhoneSheet`

Bottom sheet following the exact pattern of `_EditNameSheet`:

- Handle + title `"Telefone (WhatsApp)"`
- Subtitle: `"Usado pelo assistente financeiro via WhatsApp."`
- Phone field with mask, pre-filled with the current phone (if any)
- Validation: non-empty + 15 chars before enabling "Salvar"
- **"Salvar"** → `ProfileNotifier.setPhone(rawDigits)` → pop → `AppFeedback.showSuccess('Telefone atualizado!')`
- Error: `AppFeedback.showError(message)` without closing the sheet

**409 error detection:** `ProfileNotifier.setPhone()` will return `null` on any error. To distinguish a 409, the `updateProfile` method in `ProfileNotifier` should rethrow `DioException` with status 409, and the sheet catches it:

```dart
on DioException catch (e) {
  if (e.response?.statusCode == 409) {
    AppFeedback.showError(context, 'Número já cadastrado em outra conta.');
  } else {
    AppFeedback.showError(context, 'Erro ao salvar. Tente novamente.');
  }
}
```

---

### 9. `ProfileNotifier` update

Add semantic helper (consistent with `setNotificationsEnabled`, `setNotificationHour`):

```dart
Future<UserProfile?> setPhone(String phone) =>
    updateProfile({'phone': phone});
```

The method takes a non-nullable `String` because the `_EditPhoneSheet` does not offer a "remove phone" option (out of scope). Phone removal can be added later via `updateProfile({'phone': null})` directly.

---

## Phone Format

| Context | Format | Example |
|---------|--------|---------|
| User input / display | `(##) #####-####` (masked) | `(11) 91234-5678` |
| Internal / storage / backend | Raw digits only | `11912345678` |
| Backend field constraint | String, max 20 chars | ✓ 11 digits fits |

**Constraint:** Brazilian mobile numbers only (11 digits with DDD). International format and landlines are out of scope by design (WhatsApp bot use case requires mobile).

---

## Error Handling

| Scenario | Handling |
|----------|----------|
| `PATCH /profile` fails on onboarding | Inline error banner; "Pular" always available |
| `PATCH /profile` fails on profile page | `AppFeedback.showError`; sheet stays open |
| 409 — phone already used | `AppFeedback.showError('Número já cadastrado em outra conta.')` |
| `FlutterSecureStorage` read fails | `pendingPhone` stays `null`; onboarding skipped gracefully |
| Pending phone expires (> 7 days) | Auto-cleared on next `init()`; onboarding skipped |
| Demo mode | All phone guards skipped (`isBackendAvailable` check in redirect) |

---

## Dependencies

| Package | Purpose | Status |
|---------|---------|--------|
| `flutter_secure_storage` | Secure PII storage for pending phone | Already in `pubspec.yaml` |
| `mask_text_input_formatter` | Brazilian phone mask | **New — add to pubspec** |
| `smooth_page_indicator` | Onboarding dots (shown only with 2+ steps) | **New — add to pubspec** (import present but indicator renders only when `_steps.length > 1`; at launch with 1 step it is a no-op by design, ready for future expansion) |

`shared_preferences` is **not** used or added.

---

## Files Changed

| File | Change |
|------|--------|
| `lib/features/profile/domain/entities/user_profile.dart` | Add `phone` field |
| `lib/features/profile/domain/entities/user_profile.freezed.dart` | Regenerated |
| `lib/features/profile/domain/entities/user_profile.g.dart` | Regenerated |
| `lib/features/profile/presentation/providers/profile_provider.dart` | Add `setPhone()` |
| `lib/features/profile/presentation/pages/profile_page.dart` | Add phone tile + `_EditPhoneSheet` |
| `lib/features/auth/presentation/pages/login_page.dart` | Add phone field to sign-up tab |
| `lib/core/router/app_router.dart` | Add `PendingPhoneNotifier`, onboarding redirect, `/onboarding` route |
| `lib/core/services/pending_phone_notifier.dart` | New file — `PendingPhoneNotifier` |
| `lib/features/onboarding/presentation/pages/onboarding_page.dart` | New file |
| `pubspec.yaml` | Add `mask_text_input_formatter`, `smooth_page_indicator` |

---

## Out of Scope

- Backend changes (already done)
- Phone verification via SMS OTP
- International phone formats
- Removing / clearing a saved phone number
- Landline number support
