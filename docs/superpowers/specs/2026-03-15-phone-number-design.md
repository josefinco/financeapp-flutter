# Phone Number Feature — Design Spec

**Date:** 2026-03-15
**Status:** Approved
**Scope:** financeapp-flutter (frontend only — backend already supports the `phone` field)

---

## Overview

Add phone number collection and management to the Moneta Flutter app. The phone number is used by the WhatsApp bot to link conversations to user accounts. This feature has two entry points:

1. **Sign-up form** — required field collected during registration, persisted locally until the user's first login.
2. **Profile page** — read/update the phone number for already-logged-in users via a bottom sheet.

---

## Background & Context

- The backend `UserProfile` model already has `phone: String | None` (nullable, unique, max 20 chars).
- `GET /profile` already returns `phone` and `PATCH /profile` already accepts `phone`. **No backend changes required.**
- The Flutter `UserProfile` entity is missing the `phone` field — this must be added and code-regenerated.
- Sign-up uses Supabase Auth (`signUp()`), which requires email confirmation before the first login. Because the user is unauthenticated at sign-up time, the phone cannot be sent to the backend immediately — it must be stored temporarily.

---

## Architecture

### Approach Selected: GoRouter redirect

The `app_router.dart` already has a `redirect` function for auth guards. A second guard checks for a locally-stored pending phone number. If the user is authenticated and a pending phone exists, the router redirects to `/onboarding` before any other route.

```
sign-up
  └─ save phone to SharedPreferences ("pending_phone")
  └─ Supabase.signUp() → show "check your email"

email confirmed → login
  └─ GoRouter redirect detects: logged_in + pending_phone → /onboarding

/onboarding
  └─ user confirms / edits phone → PATCH /profile → clearPendingPhone() → /
  └─ OR skips → clearPendingPhone() → /
```

---

## Components

### 1. `PendingPhoneService`

A simple utility class wrapping `SharedPreferences`.

| Method | Description |
|--------|-------------|
| `savePendingPhone(String phone)` | Stores raw digits under key `'pending_phone'` |
| `getPendingPhone()` → `String?` | Returns stored digits or null |
| `clearPendingPhone()` | Removes the key |

Raw digits are stored (no mask), e.g. `"11912345678"`.

---

### 2. `UserProfile` entity update

Add `phone` field to the Freezed entity:

```dart
String? phone,
```

Run `dart run build_runner build --delete-conflicting-outputs` to regenerate `.freezed.dart` and `.g.dart`.

---

### 3. Phone input field + mask

Use `mask_text_input_formatter` package with mask `(##) #####-####`.

- `keyboardType: TextInputType.phone`
- Label: `"Telefone (WhatsApp)"`
- Icon: `Icons.phone_outlined`
- Validation: field must be non-empty and fully filled (15 chars with mask)

---

### 4. Sign-up form (`login_page.dart`)

A third input field appears below "Senha" when the "Criar conta" tab is active.

**Validation added to `_signUp()`:**
```
phone empty       → "Informe seu número de telefone."
phone incomplete  → "Número de telefone incompleto."
```

**After `Supabase.signUp()` succeeds:**
```dart
await PendingPhoneService.savePendingPhone(rawDigits);
// existing success message shown as before
```

The sign-up UX is otherwise unchanged.

---

### 5. GoRouter redirect (`app_router.dart`)

In the `redirect` callback, after the existing auth check:

```dart
// existing: unauthenticated → /login
// NEW:
if (authenticated) {
  final pending = await PendingPhoneService.getPendingPhone();
  if (pending != null && location != '/onboarding') {
    return '/onboarding';
  }
}
```

`/onboarding` is a top-level route (outside the `ShellRoute` — no bottom nav bar).

---

### 6. `OnboardingPage`

A full-screen page with a `PageView` structure designed for future multi-step expansion.

**Current state: 1 step — phone confirmation.**

```
┌──────────────────────────────────┐
│  [WhatsApp/bot icon]             │
│                                  │
│  Conecte seu WhatsApp            │
│  Use o assistente financeiro     │
│  Moneta direto no WhatsApp.      │
│                                  │
│  [ (11) 91234-5678           ]   │
│                                  │
│  [ Continuar ──────────────── ]  │
│                                  │
│       Pular por agora            │
└──────────────────────────────────┘
```

**"Continuar" flow:**
1. Validate phone (non-empty, complete mask)
2. Call `ProfileNotifier.setPhone(rawDigits)`
3. On success: `PendingPhoneService.clearPendingPhone()` → `context.go('/')`
4. On error: show inline error banner (do not block navigation)

**"Pular por agora" flow:**
1. `PendingPhoneService.clearPendingPhone()`
2. `context.go('/')`

**Future extensibility:**
```dart
int _currentStep = 0;
final List<Widget Function()> _steps = [
  () => _PhoneStep(...),
  // () => _FeatureShowcaseStep(...),  // add later
];
```

A `smooth_page_indicator` dot indicator is rendered when `_steps.length > 1`.

---

### 7. Profile page — phone tile (`profile_page.dart`)

New tile added in the "Conta" section, between "E-mail" and "Alterar senha":

```dart
_SettingsTile(
  icon: Icons.phone_outlined,
  iconColor: const Color(0xFF4CAF50),
  label: 'Telefone',
  trailing: Text(formattedPhone ?? 'Não cadastrado', ...),
  showArrow: true,
  onTap: () => _openEditPhone(context),
),
```

The tile reads from `profileProvider`. If `phone` is null, trailing shows `"Não cadastrado"` in muted color.

---

### 8. `_EditPhoneSheet` bottom sheet

Follows the exact same pattern as `_EditNameSheet`:

- Handle bar + title `"Telefone (WhatsApp)"`
- Subtitle: `"Usado pelo assistente financeiro via WhatsApp."`
- Phone field with mask, pre-filled with current value
- "Salvar" button → `ProfileNotifier.setPhone(rawDigits)` → pop → `AppFeedback.showSuccess`
- Error: `AppFeedback.showError` without closing the sheet

---

### 9. `ProfileNotifier` update

Add semantic helper:

```dart
Future<UserProfile?> setPhone(String? phone) =>
    updateProfile({'phone': phone});
```

---

## Phone Format

| Context | Format | Storage |
|---------|--------|---------|
| Input / display | `(##) #####-####` masked | — |
| SharedPreferences | raw digits, e.g. `"11912345678"` | 11 digits |
| Backend (`PATCH /profile`) | raw digits string | max 20 chars |

---

## Error Handling

| Scenario | Handling |
|----------|----------|
| `PATCH /profile` fails on onboarding | Inline error banner; "Pular" always available |
| `PATCH /profile` fails on profile page | `AppFeedback.showError`; sheet stays open |
| Phone already registered to another user | Backend returns 409; show "Número já cadastrado" |
| SharedPreferences read fails | `getPendingPhone()` returns null; onboarding skipped gracefully |

---

## Dependencies

| Package | Purpose | Already in pubspec? |
|---------|---------|-------------------|
| `shared_preferences` | Persist pending phone | Check required |
| `mask_text_input_formatter` | Brazilian phone mask | Check required |
| `smooth_page_indicator` | Onboarding dots (optional, shown only with 2+ steps) | Check required |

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
| `lib/core/router/app_router.dart` | Add onboarding redirect |
| `lib/core/services/pending_phone_service.dart` | New file |
| `lib/features/onboarding/presentation/pages/onboarding_page.dart` | New file |
| `pubspec.yaml` | Add missing packages if needed |

---

## Out of Scope

- Backend changes (already done)
- Phone verification via SMS OTP (not requested)
- International phone formats
- Removing a phone number (can be added later via `setPhone(null)`)
