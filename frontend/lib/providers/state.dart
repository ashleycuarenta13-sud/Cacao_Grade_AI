import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:cacao/services/api_service.dart';
import 'package:cacao/models/models.dart';

const _kTheme = 'ACC_theme';
const _kBatches = 'ACC_farmer_batches';
const _kUsers = 'ACC_registered_users';
const _kActivity = 'ACC_admin_activity';

/// Overridden in main() after SharedPreferences is ready.
final prefsProvider = Provider<SharedPreferences>(
  (ref) => throw UnimplementedError(),
);

List<Map<String, dynamic>> _readList(SharedPreferences p, String key) {
  try {
    final s = p.getString(key);
    if (s == null) return [];
    final d = jsonDecode(s);
    if (d is List) {
      return d
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }
  } catch (_) {}
  return [];
}

// ---------- Theme ----------
class ThemeNotifier extends Notifier<ThemeMode> {
  @override
  ThemeMode build() {
    final saved = ref.read(prefsProvider).getString(_kTheme);

    switch (saved) {
      case 'dark':
        return ThemeMode.dark;
      case 'system':
        return ThemeMode.system;
      case 'light':
      default:
        return ThemeMode.light;
    }
  }

  Future<void> setTheme(ThemeMode mode) async {
    state = mode;

    final value = switch (mode) {
      ThemeMode.dark => 'dark',
      ThemeMode.system => 'system',
      ThemeMode.light => 'light',
    };

    await ref.read(prefsProvider).setString(_kTheme, value);
  }

  Future<void> toggle() async {
    await setTheme(state == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark);
  }
}

final themeProvider = NotifierProvider<ThemeNotifier, ThemeMode>(
  ThemeNotifier.new,
);

// ---------- Batches ----------
class BatchesNotifier extends Notifier<List<Batch>> {
  @override
  List<Batch> build() => _readList(
    ref.read(prefsProvider),
    _kBatches,
  ).map(Batch.fromJson).toList();

  void _save() => ref
      .read(prefsProvider)
      .setString(_kBatches, jsonEncode(state.map((b) => b.toJson()).toList()));

  void add(Batch b) {
    state = [b, ...state];
    _save();
  }

  void clear() {
    state = [];
    _save();
  }
}

final batchesProvider = NotifierProvider<BatchesNotifier, List<Batch>>(
  BatchesNotifier.new,
);

/// Batch records as stored on the server (`GET /api/batches`).
///
/// Replaces the device-local [batchesProvider] for anything the user reads
/// back: the backend scopes farmers to their own batches and lets admins see
/// every one.
///
/// The account id is a dependency so this cache is discarded whenever a
/// different account signs in on the same device. Without it Riverpod would
/// keep serving the previous farmer's rows until a manual refresh.
final serverBatchesProvider = FutureProvider<List<Batch>>((ref) async {
  final userId = ref.watch(authProvider.select((user) => user?.id));
  if (userId == null) return const <Batch>[];

  final rows = await CacaoApi.fetchBatches();
  return rows.map(Batch.fromApi).toList();
});

/// Dashboard aggregation computed by the backend (`GET /api/trends`): stage
/// counts, average confidence, and the daily series.
final trendsProvider = FutureProvider<Map<String, dynamic>>((ref) {
  final userId = ref.watch(authProvider.select((user) => user?.id));
  if (userId == null) return const <String, dynamic>{};

  return CacaoApi.fetchTrends();
});

/// Centralized activity logs from PostgreSQL (admins only).
final adminActivitiesProvider =
    FutureProvider<List<Map<String, dynamic>>>((ref) {
  final userId = ref.watch(authProvider.select((user) => user?.id));
  if (userId == null) return const <Map<String, dynamic>>[];

  return CacaoApi.fetchAdminActivities();
});

/// Issue reports owned by the signed-in Farmer (`GET /api/reports/issues`).
final myIssueReportsProvider = FutureProvider<List<IssueReport>>((ref) async {
  final userId = ref.watch(authProvider.select((user) => user?.id));
  if (userId == null) return const <IssueReport>[];

  final rows = await CacaoApi.fetchMyIssueReports();
  return rows.map(IssueReport.fromJson).toList();
});

/// Every submitted issue report for Admin review (admins only).
final adminIssueReportsProvider = FutureProvider<List<IssueReport>>((
  ref,
) async {
  final userId = ref.watch(authProvider.select((user) => user?.id));
  if (userId == null) return const <IssueReport>[];

  final rows = await CacaoApi.fetchAdminIssueReports();
  return rows.map(IssueReport.fromJson).toList();
});

/// Reloads [usersProvider] from `GET /api/admin/users` (admins only).
///
/// Shared by the landing page's post-login load and by the admin console
/// after it assigns a role, so both paths refresh the same store.
Future<void> refreshUsers(WidgetRef ref) async {
  final rows = await CacaoApi.fetchUsers();
  ref
      .read(usersProvider.notifier)
      .replaceAll(rows.map(CacaoApi.userFromApi).toList());
}

// ---------- Users ----------
class UsersNotifier extends Notifier<List<AppUser>> {
  @override
  List<AppUser> build() => _readList(
    ref.read(prefsProvider),
    _kUsers,
  ).map(AppUser.fromJson).toList();

  void add(AppUser u) {
    state = [u, ...state];
    ref
        .read(prefsProvider)
        .setString(_kUsers, jsonEncode(state.map((e) => e.toJson()).toList()));
  }

  AppUser? findByEmail(String email) {
    for (final u in state) {
      if (u.email.toLowerCase() == email.trim().toLowerCase()) return u;
    }
    return null;
  }

  /// Overwrites the local list with the accounts returned by the backend.
  void replaceAll(List<AppUser> list) {
    state = list;
    ref
        .read(prefsProvider)
        .setString(_kUsers, jsonEncode(state.map((e) => e.toJson()).toList()));
  }
}

final usersProvider = NotifierProvider<UsersNotifier, List<AppUser>>(
  UsersNotifier.new,
);

// ---------- Signed-in session ----------
const _kAuthUser = 'ACC_auth_user';

enum AuthSessionStatus {
  initial,
  validating,
  authenticated,
  unauthenticated,
  backendUnavailable,
}

class AuthSessionStatusState {
  final AuthSessionStatus status;
  final String? message;

  const AuthSessionStatusState(this.status, [this.message]);

  const AuthSessionStatusState.initial() : this(AuthSessionStatus.initial);
  const AuthSessionStatusState.validating() : this(AuthSessionStatus.validating);
  const AuthSessionStatusState.authenticated()
      : this(AuthSessionStatus.authenticated);
  const AuthSessionStatusState.unauthenticated()
      : this(AuthSessionStatus.unauthenticated);
  const AuthSessionStatusState.backendUnavailable([String? message])
      : this(AuthSessionStatus.backendUnavailable, message);

  bool get isLoading =>
      status == AuthSessionStatus.initial ||
      status == AuthSessionStatus.validating;
}

class AuthSessionStatusNotifier extends Notifier<AuthSessionStatusState> {
  @override
  AuthSessionStatusState build() => const AuthSessionStatusState.initial();

  void set(AuthSessionStatusState next) => state = next;
}

final authSessionStatusProvider =
    NotifierProvider<AuthSessionStatusNotifier, AuthSessionStatusState>(
      AuthSessionStatusNotifier.new,
    );

/// The account that is currently logged in. Persisted to SharedPreferences so
/// the session survives restart, but persisted sessions must be validated by
/// [restoreSession] before being trusted for navigation.
class AuthNotifier extends Notifier<AppUser?> {
  int _validationGeneration = 0;
  Future<void>? _restoreFuture;

  @override
  AppUser? build() {
    final prefs = ref.read(prefsProvider);
    final raw = prefs.getString(_kAuthUser);
    if (raw == null) return null;
    try {
      return AppUser.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  bool get hasPersistedSession {
    final prefs = ref.read(prefsProvider);
    return prefs.getString(_kAuthUser) != null;
  }

  Future<void> restoreSession() {
    final inFlight = _restoreFuture;
    if (inFlight != null) return inFlight;
    final future = _restoreSession();
    _restoreFuture = future;
    return future.whenComplete(() {
      if (identical(_restoreFuture, future)) {
        _restoreFuture = null;
      }
    });
  }

  Future<void> _restoreSession() async {
    final prefs = ref.read(prefsProvider);
    final raw = prefs.getString(_kAuthUser);
    final token = await CacaoApi.readToken();
    if (raw == null || token == null || token.isEmpty) {
      await _clearPersistedAuth(clearToken: token != null && token.isNotEmpty);
      _setStatus(const AuthSessionStatusState.unauthenticated());
      return;
    }

    final generation = ++_validationGeneration;
    _setStatus(const AuthSessionStatusState.validating());

    final result = await CacaoApi.validateSession();
    if (generation != _validationGeneration) return;

    switch (result.status) {
      case AuthValidationStatus.authenticated:
        final user = result.user;
        if (user == null) {
          await _clearPersistedAuth(clearToken: true);
          _setStatus(const AuthSessionStatusState.unauthenticated());
          return;
        }
        final previousId = state?.id;
        state = user;
        if (previousId != null && previousId != user.id) {
          _resetAccountScopedData();
        }
        await prefs.setString(_kAuthUser, jsonEncode(user.toJson()));
        _setStatus(const AuthSessionStatusState.authenticated());
        return;
      case AuthValidationStatus.invalid:
        await _clearPersistedAuth(clearToken: false);
        _setStatus(const AuthSessionStatusState.unauthenticated());
        return;
      case AuthValidationStatus.unavailable:
        _setStatus(AuthSessionStatusState.backendUnavailable(result.message));
        return;
    }
  }

  Future<void> signIn(AppUser user) async {
    _validationGeneration++;
    _resetAccountScopedData();
    state = user;
    await ref.read(prefsProvider).setString(_kAuthUser, jsonEncode(user.toJson()));
    _setStatus(const AuthSessionStatusState.authenticated());
  }

  Future<void> signOut({bool clearServerSession = false}) async {
    _validationGeneration++;
    final token = await CacaoApi.readToken();
    await _clearPersistedAuth(clearToken: true);
    _setStatus(const AuthSessionStatusState.unauthenticated());
    if (clearServerSession) {
      if (token != null && token.isNotEmpty) {
        try {
          await CacaoApi.client.post('/api/auth/logout');
        } catch (_) {
          // Local session already cleared.
        }
      }
    }
  }

  Future<void> clearInvalidSession() async {
    _validationGeneration++;
    await _clearPersistedAuth(clearToken: true);
    _setStatus(const AuthSessionStatusState.unauthenticated());
  }

  Future<void> _clearPersistedAuth({required bool clearToken}) async {
    state = null;
    _resetAccountScopedData();
    await ref.read(prefsProvider).remove(_kAuthUser);
    if (clearToken) {
      await CacaoApi.clearToken();
    }
  }

  /// Discards device-local data that belongs to the account that was just
  /// signed out. Server-backed providers watch [authProvider] themselves, so
  /// Riverpod refetches them for the new account without a manual invalidate.
  void _resetAccountScopedData() {
    ref.read(batchesProvider.notifier).clear();
  }

  void _setStatus(AuthSessionStatusState next) {
    ref.read(authSessionStatusProvider.notifier).set(next);
  }
}

final authProvider = NotifierProvider<AuthNotifier, AppUser?>(AuthNotifier.new);

// ---------- Activity log ----------
class ActivityNotifier extends Notifier<List<ActivityItem>> {
  @override
  List<ActivityItem> build() => _readList(
    ref.read(prefsProvider),
    _kActivity,
  ).map(ActivityItem.fromJson).toList();

  void _save() => ref
      .read(prefsProvider)
      .setString(_kActivity, jsonEncode(state.map((e) => e.toJson()).toList()));

  void log(String action, String details) {
    state = [
      ActivityItem(action: action, details: details, time: DateTime.now()),
      ...state,
    ];
    _save();
  }

  void clear() {
    state = [];
    _save();
  }
}

final activityProvider = NotifierProvider<ActivityNotifier, List<ActivityItem>>(
  ActivityNotifier.new,
);
