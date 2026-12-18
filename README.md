# SkinSense (Flutter)

## Anggota Kelompok
1. Wikandika Setya Nugroho - 5026241033 - Sudukk
2. Gusti Ayu Wedha Putri Surya - 5026241083 - wedha132
3. Fathur Ramadhani Nur Rofiq - 5026241091 - ramafathrr
4. Raden Muhammad Raissa Wirabuwana - 5026241097 - radenraissa
5. Dedy Irama - 5026241107 - dedyirama-id
6. Kaka Agastya Herlambang Wahyudi - 5026241115 - kaka-agastya
7. Achmad Zulfikar El Farrel - 5026241123 - neutralcheeze

Flutter rewrite of the MelanoSense Expo app. You take or pick a photo of a skin lesion, a 10-class
ONNX model runs **on the phone**, and the result (photo, risk score, per-class probabilities) is
saved to Supabase. SkinSense is a screening aid. It does not replace a doctor.

## Stack

| Part | What |
| --- | --- |
| App | Flutter 3.47 / Dart 3.13, go_router, Android + iOS |
| Model | `assets/models/skin10_mobileone.onnx` (MobileOne-S4 distilled), run with `flutter_onnxruntime` |
| Backend | Same Supabase project as the Expo app: Auth, `profiles`, `scans`, private bucket `scan-images` |

## Setup

```bash
flutter pub get
```

Then create your local config. The app reads it at build time through `--dart-define-from-file`,
which accepts either a `.env` file or a `.json` file. Pick one format, you don't need both.

**Option A: `.env`**

```bash
cp .env.example .env   # fill SUPABASE_URL and SUPABASE_PUBLISHABLE_KEY (or SUPABASE_ANON_KEY)
```

**Option B: `.env.json`**

Create `.env.json` in the project root with the same keys:

```json
{
  "SUPABASE_URL": "https://<project-ref>.supabase.co",
  "SUPABASE_PUBLISHABLE_KEY": "<your-publishable-key>"
}
```

Use `SUPABASE_ANON_KEY` instead of `SUPABASE_PUBLISHABLE_KEY` if the project still uses the legacy
anon key. Keep every value as a quoted string. The file must be valid JSON, so no comments and no
trailing commas. Flutter picks the parser from the file extension, so the name must end in `.json`.

Whichever format you use, the file is compiled into the app, and **every key in it ends up in the
binary**. Only put client-safe keys there. The service-role key lives in `supabase/.env`
(server-side use only, never passed to a Flutter build). `.env`, `.env.json` and `supabase/.env`
are all gitignored.

## Run / build

Pass the config file you created. With `.env`:

```bash
flutter run --dart-define-from-file=.env
flutter build apk --release --dart-define-from-file=.env
flutter build ipa --dart-define-from-file=.env          # on macOS; iOS 16+, CocoaPods static linkage
```

With `.env.json`:

```bash
flutter run --dart-define-from-file=.env.json
flutter build apk --release --dart-define-from-file=.env.json
flutter build ipa --dart-define-from-file=.env.json     # on macOS; iOS 16+, CocoaPods static linkage
```

Android needs NDK 28.2.13676358. Release builds are signed with the debug key; add a real
signing config before publishing.
## Checks

```bash
flutter analyze
flutter test
```

## Layout

```
lib/
  main.dart        Supabase init, router (auth redirect), bottom navbar shell
  logic.dart       pure logic: classifier pre/post-processing, formatters, validation, error text
  services.dart    Supabase queries/storage, ONNX session and image preprocessing
  theme.dart       colors and type scale (use these, not raw values)
  widgets.dart     shared UI: AppButton, fields, Viewfinder, FormScreen, dialogs
  screens/         auth, home, process, history (+ detail and PDF), profile (+ edit, guide)
supabase/          migrations and data backups copied from the Expo project
test/logic_test.dart
```

## The model

- Input `image`, float32 `[1, 3, 256, 256]`: the photo is resized straight to 256x256 and
  normalized with ImageNet mean/std.
- Outputs `binary_logit` `[1]` (sigmoid = cancer risk) and `class_logits` `[1, 10]` (softmax).
- **Cancer detected** when risk >= `cancerThreshold` (0.315). The headline class is the most likely
  class within the group matching that decision.
- To swap the model: keep input/output names and shapes, replace the `.onnx`, bump `modelVersion`
  in `lib/logic.dart`, and update the reference logits in `test/logic_test.dart`.

## Database

Unchanged from the Expo app. For a new project: create a private bucket `scan-images`, then run
`supabase/migrations/*.sql` in name order. Photos are stored at `scan-images/<user_id>/<ms>.jpg`.

Deleting an account (Profil > Hapus Akun) removes the user's photos through the Storage API, then calls the
`delete_own_account()` RPC from `20261115000000_delete_own_account.sql`, which deletes their scans, profile and
auth user. Run that migration before using the feature.

## Conventions

UI copy is Indonesian, sentence case. Font is Manrope only. Show users plain error text, never raw
database messages (`getSafeErrorMessage`).
