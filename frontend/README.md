# CacaoGrade AI — Flutter App

The **client** of **CacaoGrade AI** (IT 110 Activity 2). Talks to the FastAPI backend in
`../backend/` over HTTP.

This is the only client now — the old HTML/CSS/JS web app has been removed.

## Layout

```
lib/
├── core/
│   ├── api_service.dart     # HTTP client (CacaoApi) + token storage
│   ├── state.dart           # Riverpod providers: auth, users, batches, activity
│   ├── pending_uploads.dart # offline queue: photos the classifier could not take
│   ├── dashboard_shell.dart # shared sidebar + bottom navigation + topbar
│   ├── theme.dart           # dark/light theme
│   ├── widgets.dart         # shared UI pieces
│   └── models.dart          # Batch, AppUser, roleLabel/roleSlug/stageName
└── screens/
    ├── landing_page.dart    # landing + login/register dialog
    ├── farmer_dashboard.dart              # upload / classify, history, profile
    └── admin_dashboard.dart               # user management + system monitoring

assets/images/               # bundled images (logo, hero, bean stages)
test/                        # widget, auth-flow, classify, and role-boundary tests
```

Each portal is picked by `buildPortal()` in `routes/portal.dart` from the role the
backend returns. Only `farmer` and `admin` are supported: the backend rejects any
other role at login, and `buildPortal()` refuses to open a portal for it. Admins
see every batch; farmers are scoped to their own.

`DashboardShell` shows a sidebar at 960px and above, and a Material `NavigationBar`
below it, so the app keeps the *"bottom navigation and role-based routing"* the
document asks for on a phone.

### When the backend is unreachable

`providers/pending_uploads.dart` keeps a cut-test photo the classifier could not take,
writes it to `SharedPreferences`, shows it in the **Pending Uploads** panel on the
farmer's Classify screen, and replays it every 20 seconds. Discarding is always the
farmer's decision — Activity 2, Part E rules out silently losing the photo.

## Run

```bash
flutter pub get
flutter run -d chrome --web-port=3000
```

Keep port 3000: it is the local origin configured for Google Sign-In.

`flutter analyze` and `flutter test` are the quality gates (0 errors / 0 warnings; the full suite passes).

## Backend URL

`kApiBaseUrl` in `lib/core/api_service.dart`:

- Web / desktop → `http://127.0.0.1:8000` (default)
- Android emulator → `http://10.0.2.2:8000`
- Real device → your PC's LAN IP, e.g. `http://192.168.1.10:8000`

## Version pins

- `google_fonts: ^8.0.0` — 9.x pulls a `material_ui` package whose `TextTheme` is a
  different class from Flutter's, which breaks `core/theme.dart`.
- `file_picker: 10.3.7` — 13.x removed `FilePicker.platform`.
