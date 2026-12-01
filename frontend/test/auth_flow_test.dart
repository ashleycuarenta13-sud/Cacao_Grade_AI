import 'dart:convert';
import 'dart:typed_data';

import 'package:cacao/services/api_service.dart';
import 'package:cacao/models/models.dart';
import 'package:cacao/providers/pending_uploads.dart';
import 'package:cacao/providers/state.dart';
import 'package:cacao/routes/portal.dart';
import 'package:cacao/app.dart';
import 'package:cacao/screens/admin/admin_dashboard.dart';
import 'package:cacao/screens/farmer/farmer_dashboard.dart';
import 'package:cacao/theme.dart';
import 'package:cacao/widgets/dashboard_shell.dart';
import 'package:cacao/widgets/widgets.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_backend.dart';

/// The payload shape the FastAPI backend returns for `/api/auth/*`.
const Map<String, dynamic> _farmerJson = {
  'id': 1,
  'full_name': 'Rico Respecia',
  'email': 'rico@example.com',
  'role': 'farmer',
};

const Map<String, dynamic> _adminJson = {
  'id': 5,
  'full_name': 'Cacao Admin',
  'email': 'admin@example.com',
  'role': 'admin',
};

/// A row exactly as `GET /api/batches` returns it (PostgreSQL-shaped).
const Map<String, dynamic> _batchJson = {
  'id': 7,
  'user_id': 1,
  'name': 'North Plot Batch',
  'notes': 'Harvested from the north plot.',
  'batch_notes': 'North plot batch notes: dried for two days.',
  'latest_quality_notes': 'North plot cut test has an even brown crumb.',
  'latest_recommendation': 'North plot beans meet the quality target.',
  'status': 'Classified',
  'created_at': '2026-10-14T09:00:00',
  'farmer': 'Rico Respecia',
  'record_count': 3,
  'last_classification_at': '2026-10-14T09:05:00',
  'latest_stage': 'well_fermented',
  'latest_confidence': 0.84,
  'latest_filename': 'cut-test-001.jpg',
};

/// A batch that graded badly - the admin review flags it for a closer look.
const Map<String, dynamic> _riskyBatchJson = {
  'id': 8,
  'user_id': 1,
  'name': 'South Plot Batch',
  'notes': 'Late harvest.',
  'batch_notes': 'South plot batch notes: late harvest.',
  'latest_quality_notes': 'South plot cut test is uneven.',
  'latest_recommendation': 'South plot beans need closer review.',
  'status': 'Classified',
  'created_at': '2026-10-13T09:00:00',
  'farmer': 'Ashley Cuarenta',
  'record_count': 1,
  'last_classification_at': '2026-10-13T09:05:00',
  'latest_stage': 'over_fermented',
  'latest_confidence': 0.62,
  'latest_filename': 'cut-test-002.jpg',
};

const Map<String, dynamic> _pendingBatchJson = {
  'id': 9,
  'name': 'Pending North Plot Batch',
  'status': 'Pending',
  'created_at': '2026-11-27T09:00:00',
  'farmer': 'Rico Respecia',
  'record_count': 0,
};

/// The two supported roles, as `GET /api/roles` returns them.
const List<Map<String, dynamic>> _rolesJson = [
  {'name': 'farmer', 'description': 'Uploads cut-test photos for grading.'},
  {'name': 'admin', 'description': 'Manages users and settings.'},
];

const List<String> _roleSlugs = ['farmer', 'admin'];

/// Stands in for the FastAPI backend so the widget tests never hit the network.
Dio buildMockClient({
  Map<String, dynamic>? user,
  bool failLogin = false,
  List<Map<String, dynamic>>? users,
  List<Map<String, dynamic>> batches = const [_batchJson, _riskyBatchJson],
  List<Map<String, dynamic>> activityRows = const [],
  List<Map<String, dynamic>> issueReports = const [],
  List<Map<String, dynamic>>? reportStatusCalls,

  /// When set, `POST /api/classify` answers with this status instead of
  /// succeeding — used to drive the offline/pending-queue tests from
  /// Activity 2, Part E.
  int? classifyStatus,

  /// Collects one entry per classify attempt, so a test can prove the queue
  /// really did replay the photo.
  List<int>? classifyCalls,

  /// Captures the two unauthenticated password-reset requests.
  List<Map<String, dynamic>>? resetCalls,

  /// Captures each batch asked for by `GET /api/batches/{id}`.
  List<String>? batchDetailCalls,

  /// Forces a generic error response from either reset endpoint.
  int resetStatus = 200,

  /// Status for `GET /api/auth/profile` session validation. Default 200.
  int profileStatus = 200,

  /// User payload for `GET /api/auth/profile`. Defaults to [user] or farmer.
  Map<String, dynamic>? profileUser,

  /// Optional delay for profile validation to simulate slow/unavailable states.
  Duration profileDelay = Duration.zero,

  /// When true, profile validation throws a connection error.
  bool profileUnavailable = false,

  /// Counts profile validation calls.
  List<int>? profileCalls,
}) {
  return fakeBackend((request) async {
    const headers = {'content-type': 'application/json'};

    // PATCH /api/admin/reports/issues/{id}/status - admin review.
    final reportStatus = RegExp(r'^/api/admin/reports/issues/(\d+)/status$')
        .firstMatch(request.url.path);
    if (request.method == 'PATCH' && reportStatus != null) {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      final status = '${body['status'] ?? ''}';
      reportStatusCalls?.add({
        'id': int.parse(reportStatus.group(1)!),
        'status': status,
      });
      return http.Response(
        jsonEncode({
          'status': 'success',
          'data': {
            'id': int.parse(reportStatus.group(1)!),
            'farmer_id': 7,
            'title': 'Wrong grade for batch',
            'category': 'Wrong Grade Result',
            'location': 'North Plot',
            'description': 'The saved cut test does not match the grade.',
            'status': status,
            'created_at': '2026-12-01T08:30:00Z',
            'updated_at': '2026-12-01T08:30:00Z',
          },
        }),
        200,
        headers: headers,
      );
    }

    // PATCH /api/admin/users/{id} - role assignment, admins only.
    final roleChange = RegExp(r'^/api/admin/users/(\d+)$')
        .firstMatch(request.url.path);
    if (request.method == 'PATCH' && roleChange != null) {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      final slug = '${body['role'] ?? ''}';
      if (!_roleSlugs.contains(slug)) {
        return http.Response(
          jsonEncode({'detail': 'Unknown role.'}),
          400,
          headers: headers,
        );
      }
      return http.Response(
        jsonEncode({
          'status': 'success',
          'user': {
            'id': int.parse(roleChange.group(1)!),
            'full_name': 'Updated Account',
            'email': 'updated@example.com',
            'role': slug,
          },
        }),
        200,
        headers: headers,
      );
    }

    if (request.url.path == '/api/auth/profile') {
      profileCalls?.add(profileStatus);
      if (profileDelay > Duration.zero) {
        await Future<void>.delayed(profileDelay);
      }
      if (profileUnavailable) {
        throw DioException(
          requestOptions: RequestOptions(path: request.url.path),
          type: DioExceptionType.connectionError,
          message: 'connection error',
        );
      }
      if (request.method == 'GET') {
        if (profileStatus != 200) {
          return http.Response(
            jsonEncode({'detail': 'Session expired or not logged in.'}),
            profileStatus,
            headers: headers,
          );
        }
        return http.Response(
          jsonEncode({
            'status': 'success',
            'user': profileUser ?? user ?? _farmerJson,
          }),
          200,
          headers: headers,
        );
      }
      if (request.method == 'PUT') {
        return http.Response(
          jsonEncode({
            'status': 'success',
            'user': profileUser ?? user ?? _farmerJson,
          }),
          200,
          headers: headers,
        );
      }
    }

    // GET /api/batches/{id} - saved photo and validation for one batch only.
    final detailMatch = RegExp(r'^/api/batches/(\d+)$')
        .firstMatch(request.url.path);
    if (request.method == 'GET' && detailMatch != null) {
      final requestedId = int.parse(detailMatch.group(1)!);
      batchDetailCalls?.add('$requestedId');
      Map<String, dynamic>? row;
      for (final batch in batches) {
        if ('${batch['id']}' == '$requestedId') {
          row = batch;
          break;
        }
      }
      if (row == null) {
        return http.Response(
          jsonEncode({'detail': 'Batch not found.'}),
          404,
          headers: headers,
        );
      }
      final detail = Map<String, dynamic>.from(row);
      detail['records'] = [
        {
          'id': 900 + requestedId,
          'image_url': '/uploads/cut-test-$requestedId.jpg',
          'quality_notes': row['latest_quality_notes'] ?? '',
          'recommendation': row['latest_recommendation'] ?? '',
          'validation': {
            'valid': true,
            'detail': 'Cut-test image accepted for batch $requestedId.',
          },
          'created_at': row['last_classification_at'] ?? row['created_at'],
        },
      ];
      return http.Response(
        jsonEncode({'status': 'success', 'batch': detail}),
        200,
        headers: headers,
      );
    }

    switch (request.url.path) {
      case '/api/auth/login':
        if (failLogin) {
          return http.Response(
            jsonEncode({'detail': 'Incorrect email or password.'}),
            401,
            headers: headers,
          );
        }
        return http.Response(
          jsonEncode({
            'status': 'success',
            'token': 'test-token',
            'user': user ?? _farmerJson,
          }),
          200,
          headers: headers,
        );

      case '/api/auth/register':
        return http.Response(
          jsonEncode({
            'status': 'success',
            'token': 'test-token',
            'user': user ?? _farmerJson,
          }),
          200,
          headers: headers,
        );

      case '/api/auth/logout':
        return http.Response(
          jsonEncode({'status': 'success'}),
          200,
          headers: headers,
        );

      case '/api/auth/forgot-password':
        resetCalls?.add({
          'path': request.url.path,
          'body': jsonDecode(request.body),
        });
        if (resetStatus >= 400) {
          return http.Response(
            jsonEncode({
              'detail': 'Too many requests. Please try again later.',
            }),
            resetStatus,
            headers: headers,
          );
        }
        return http.Response(
          jsonEncode({
            'status': 'success',
            'message': 'If an account exists for that email, a reset link has been sent.',
            // A decoy: public reset responses must never create a session.
            'token': 'must-not-be-saved',
          }),
          200,
          headers: headers,
        );

      case '/api/auth/reset-password':
        resetCalls?.add({
          'path': request.url.path,
          'body': jsonDecode(request.body),
        });
        if (resetStatus >= 400) {
          return http.Response(
            jsonEncode({
              'detail': 'This reset link is invalid or has expired.',
            }),
            resetStatus,
            headers: headers,
          );
        }
        return http.Response(
          jsonEncode({
            'status': 'success',
            'message': 'Password updated successfully.',
            // A decoy: public reset responses must never create a session.
            'token': 'must-not-be-saved',
          }),
          200,
          headers: headers,
        );

      case '/api/admin/users':
        return http.Response(
          jsonEncode({
            'status': 'success',
            'count': (users ?? [_adminJson, _farmerJson]).length,
            'data': users ?? [_adminJson, _farmerJson],
          }),
          200,
          headers: headers,
        );

      case '/api/admin/activity':
        return http.Response(
          jsonEncode({
            'status': 'success',
            'count': activityRows.length,
            'data': activityRows,
          }),
          200,
          headers: headers,
        );

      case '/api/admin/reports/issues':
        return http.Response(
          jsonEncode({
            'status': 'success',
            'count': issueReports.length,
            'data': issueReports,
          }),
          200,
          headers: headers,
        );

      // The Farmer dashboard and Report an Issue page watch the same provider.
      case '/api/reports/issues':
        return http.Response(
          jsonEncode({
            'status': 'success',
            'count': issueReports.length,
            'data': issueReports,
          }),
          200,
          headers: headers,
        );

      // Part D: the backend stores the photo, runs the CNN, writes the
      // quality note/recommendation, and answers with that payload.
      case '/api/classify':
        classifyCalls?.add(request.url.hashCode);
        if (classifyStatus != null) {
          final detail = classifyStatus == 400
              ? 'CNN service could not read the image.'
              : 'CNN service is unavailable.';
          return http.Response(
            jsonEncode({'detail': detail}),
            classifyStatus,
            headers: headers,
          );
        }
        return http.Response(
          jsonEncode({
            'status': 'success',
            'id': 42,
            'predicted_class': 'well_fermented',
            'confidence': 0.87,
            'quality_notes': 'Cut surface is an even rich brown.',
            'recommendation': 'Well-fermented cacao bean.',
            'image_url': '/uploads/abc123.jpg',
            'engine': 'heuristic',
          }),
          200,
          headers: headers,
        );

      case '/api/history':
        return http.Response(
          jsonEncode({
            'status': 'success',
            'count': 0,
            'scope': 'own',
            'data': [],
          }),
          200,
          headers: headers,
        );

      case '/api/roles':
        return http.Response(
          jsonEncode({
            'status': 'success',
            'count': _rolesJson.length,
            'data': _rolesJson,
          }),
          200,
          headers: headers,
        );

      case '/api/batches':
        return http.Response(
          jsonEncode({
            'status': 'success',
            'count': batches.length,
            'scope': 'own',
            'data': batches,
          }),
          200,
          headers: headers,
        );

      case '/api/trends':
        return http.Response(
          jsonEncode({
            'status': 'success',
            'scope': 'own',
            'total_records': 3,
            'total_batches': 1,
            'average_confidence': 0.812,
            'stages': [
              {'stage': 'unfermented', 'count': 0, 'average_confidence': 0.0},
              {
                'stage': 'partially_fermented',
                'count': 1,
                'average_confidence': 0.75,
              },
              {
                'stage': 'well_fermented',
                'count': 2,
                'average_confidence': 0.84,
              },
              {
                'stage': 'over_fermented',
                'count': 0,
                'average_confidence': 0.0,
              },
            ],
            'daily': [
              {'day': '2026-10-14', 'count': 3},
            ],
          }),
          200,
          headers: headers,
        );

      default:
        return http.Response(
          jsonEncode({'detail': 'Not found.'}),
          404,
          headers: headers,
        );
    }
  });
}

Future<void> pumpApp(
  WidgetTester tester, {
  Map<String, String> seedPrefs = const {},
}) async {
  SharedPreferences.setMockInitialValues(seedPrefs);
  final prefs = await SharedPreferences.getInstance();

  await tester.pumpWidget(
    ProviderScope(
      overrides: [prefsProvider.overrideWithValue(prefs)],
      child: const CacaoGradeApp(),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> fillAndSubmitLogin(
  WidgetTester tester, {
  String email = 'rico@example.com',
  String password = 'password123',
}) async {
  await tester.tap(find.text('Login').first);
  await tester.pumpAndSettle();

  final fields = find.byType(TextField);
  expect(fields, findsNWidgets(2));

  await tester.enterText(fields.at(0), email);
  await tester.enterText(fields.at(1), password);

  await tester.tap(find.widgetWithText(FilledButton, 'Log In'));
  await tester.pumpAndSettle();
}

void main() {
  void useWideScreen(WidgetTester tester) {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }

  // The classification dialog uses SelectableText for long saved AI notes,
  // while labels and short values remain plain Text widgets.
  Finder exactText(String value) => find.byWidgetPredicate(
    (widget) =>
        (widget is Text && widget.data == value) ||
        (widget is SelectableText && widget.data == value),
  );

  setUp(() {
    CacaoApi.client = buildMockClient();
  });

  testWidgets('farmer login opens the farmer portal', (tester) async {
    useWideScreen(tester);
    await pumpApp(tester);

    await fillAndSubmitLogin(tester);

    expect(find.text('Dashboard'), findsWidgets);
    expect(find.text('Classify Beans'), findsWidgets);
    expect(find.text('Batch History'), findsWidgets);

    // Farmer must not see the admin workspace.
    expect(find.text('User Administration'), findsNothing);
  });

  testWidgets('a phone-width portal routes through the bottom navigation', (
    tester,
  ) async {
    // The landing page has its own phone layout, which is not what is under
    // test here, so sign in wide and then shrink the window. The shell reads
    // the width in build(), so it swaps the sidebar for the bottom bar.
    useWideScreen(tester);
    await pumpApp(tester);
    await fillAndSubmitLogin(tester);

    tester.view.physicalSize = const Size(430, 900);
    await tester.pumpAndSettle();

    // Activity 2, Part A - "bottom navigation and role-based routing".
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(NavigationDestination), findsNWidgets(5));

    // The sidebar is gone at this width; its entries moved into the bar.
    expect(find.text('Back to Home'), findsNothing);
    final nav = find.byType(NavigationBar);
    final destinationFinder = find.byType(NavigationDestination);
    final labels = List<String>.generate(destinationFinder.evaluate().length, (
      i,
    ) {
      return tester
          .widget<NavigationDestination>(destinationFinder.at(i))
          .label;
    });
    expect(labels, [
      'Dashboard',
      'Classify Beans',
      'Batch History',
      'Report an Issue',
      'Account Settings',
    ]);
    expect(
      find.descendant(of: nav, matching: exactText('Dashboard')),
      findsOneWidget,
    );

    // A role never gains or loses a destination by rotating the device.
    expect(find.text('User Administration'), findsNothing);

    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.byIcon(Icons.photo_camera_outlined),
      ),
    );
    await tester.pumpAndSettle();

    // The title appears in the top bar and again as the page heading.
    expect(find.text('Classify Beans'), findsWidgets);
  });

  testWidgets('the bottom bar switches screens and tracks the selection', (
    tester,
  ) async {
    useWideScreen(tester);
    await pumpApp(tester);
    await fillAndSubmitLogin(tester);

    tester.view.physicalSize = const Size(430, 900);
    await tester.pumpAndSettle();

    // The dashboard is the landing screen inside the portal.
    expect(find.textContaining('CACAO QUALITY MANAGEMENT'), findsOneWidget);

    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.byIcon(Icons.inventory_2_outlined),
      ),
    );
    await tester.pumpAndSettle();

    // Batch History carries its own heading rather than the greeting.
    expect(find.textContaining('CACAO QUALITY MANAGEMENT'), findsNothing);

    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.byIcon(Icons.report_problem_outlined),
      ),
    );
    await tester.pumpAndSettle();

    // Report an Issue uses the same shell header as Batch History: the
    // breadcrumb and page title live in the portal top bar, not the body.
    final shell = tester.widget<DashboardShell>(find.byType(DashboardShell));
    expect(shell.breadcrumb, 'Workspace / Farmer Portal');
    expect(shell.titles[3], 'Report an Issue');
    expect(find.text('Workspace / Farmer Portal'), findsOneWidget);
    expect(find.text('Home / Report an Issue'), findsNothing);
    expect(find.text('Submit a Report'), findsOneWidget);
    expect(find.text('My Reports'), findsOneWidget);

    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.byIcon(Icons.person_outline),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Account Settings'), findsWidgets);
  });

  testWidgets('farmer sidebar order puts Report an Issue before settings', (
    tester,
  ) async {
    useWideScreen(tester);
    await pumpApp(tester);
    await fillAndSubmitLogin(tester);

    final report = find.text('Report an Issue').first;
    final settings = find.text('Account Settings').first;
    expect(report, findsOneWidget);
    expect(settings, findsOneWidget);
    expect(find.text('My Profile'), findsNothing);
    expect(
      tester.getCenter(report).dy,
      lessThan(tester.getCenter(settings).dy),
    );

    await tester.tap(report);
    await tester.pumpAndSettle();
    final shell = tester.widget<DashboardShell>(find.byType(DashboardShell));
    expect(shell.titles[3], 'Report an Issue');
    expect(find.text('Workspace / Farmer Portal'), findsOneWidget);
    expect(find.text('Home / Report an Issue'), findsNothing);
    expect(find.text('Submit a Report'), findsOneWidget);

    await tester.tap(settings);
    await tester.pumpAndSettle();
    expect(find.text('Account Settings'), findsWidgets);
  });

  testWidgets('Report an Issue reuses the Batch History page header', (
    tester,
  ) async {
    useWideScreen(tester);
    await pumpApp(tester);
    await fillAndSubmitLogin(tester);

    // The shell renders the page title at 20px/w800; no Report an Issue body
    // heading shares that style, so this isolates the top-bar title text.
    Finder headerTitle(String title) => find.byWidgetPredicate(
      (widget) =>
          widget is Text &&
          widget.data == title &&
          widget.style?.fontSize == 20 &&
          widget.style?.fontWeight == FontWeight.w800,
    );

    await tester.tap(find.text('Batch History').first);
    await tester.pumpAndSettle();

    expect(headerTitle('Batch History'), findsOneWidget);
    final batchBreadcrumb = tester.getRect(
      find.text('Workspace / Farmer Portal'),
    );
    final batchTitle = tester.getRect(headerTitle('Batch History'));

    await tester.tap(find.text('Report an Issue').first);
    await tester.pumpAndSettle();

    expect(headerTitle('Report an Issue'), findsOneWidget);
    final reportBreadcrumb = tester.getRect(
      find.text('Workspace / Farmer Portal'),
    );
    final reportTitle = tester.getRect(headerTitle('Report an Issue'));

    // Same shell header: identical breadcrumb and title geometry.
    expect(reportBreadcrumb.top, batchBreadcrumb.top);
    expect(reportBreadcrumb.height, batchBreadcrumb.height);
    expect(reportTitle.top, batchTitle.top);
    expect(reportTitle.height, batchTitle.height);
    expect(reportTitle.left, batchTitle.left);

    // The old body-level heading and breadcrumb are gone.
    expect(find.text('Home / Report an Issue'), findsNothing);
    expect(find.text('Submit a Report'), findsOneWidget);
    expect(find.text('My Reports'), findsOneWidget);
  });

  testWidgets('the admin portal fits all destinations on a phone', (
    tester,
  ) async {
    CacaoApi.client = buildMockClient(user: _adminJson);
    useWideScreen(tester);
    await pumpApp(tester);
    await fillAndSubmitLogin(tester, email: 'admin@example.com');

    tester.view.physicalSize = const Size(430, 900);
    await tester.pumpAndSettle();

    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(NavigationDestination), findsNWidgets(6));
    final destinationFinder = find.byType(NavigationDestination);
    final labels = List<String>.generate(destinationFinder.evaluate().length, (
      i,
    ) {
      return tester
          .widget<NavigationDestination>(destinationFinder.at(i))
          .label;
    });
    expect(labels, [
      'Dashboard Overview',
      'User Administration',
      'Batch Records Management',
      'Classification Records',
      'Issue Reports',
      'Account Settings',
    ]);

    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.byIcon(Icons.group_outlined),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('User Administration'), findsWidgets);
  });

  testWidgets('admin can review an issue report and change its status', (
    tester,
  ) async {
    final statusCalls = <Map<String, dynamic>>[];
    const report = {
      'id': 42,
      'farmer_id': 7,
      'title': 'Wrong grade for batch',
      'category': 'Wrong Grade Result',
      'location': 'North Plot',
      'description': 'The saved cut test does not match the grade.',
      'status': 'Open',
      'farmer_name': 'Test Farmer',
      'farmer_email': 'farmer@example.com',
      'created_at': '2026-12-01T08:30:00Z',
      'updated_at': '2026-12-01T08:30:00Z',
    };
    CacaoApi.client = buildMockClient(
      user: _adminJson,
      issueReports: [report],
      reportStatusCalls: statusCalls,
    );
    useWideScreen(tester);
    await pumpApp(tester);
    await fillAndSubmitLogin(tester, email: 'admin@example.com');

    await tester.tap(find.text('Issue Reports').first);
    await tester.pumpAndSettle();

    expect(find.text('Issue Reports'), findsWidgets);
    expect(find.widgetWithText(SectionHeading, 'Issue Reports'), findsNothing);
    expect(find.text('Wrong grade for batch'), findsOneWidget);

    final statusDropdown = find.byKey(const ValueKey('issue-status-42'));
    await tester.ensureVisible(statusDropdown);
    await tester.tap(statusDropdown);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Resolved').last);
    await tester.pumpAndSettle();

    expect(statusCalls, hasLength(1));
    expect(statusCalls.single['status'], 'Resolved');
    expect(find.text('Report marked as Resolved.'), findsOneWidget);
  });

  // Activity 2, Part E names network dependency as the main risk and asks that
  // uploads be "queued or clearly flagged as pending rather than silently
  // lost"; the reflection adds "automatically retry ... once connectivity is
  // restored". These cover that contract.

  /// Stands in for a relaunched app sharing the same local storage.
  ///
  /// A token is seeded because `CacaoApi.classify` refuses without a session,
  /// exactly as the backend would (Part D, step 4).
  Future<ProviderContainer> makeContainer({
    Map<String, Object> seed = const {},
  }) async {
    SharedPreferences.setMockInitialValues({
      'cacao_auth_token': 'test-token',
      ...seed,
    });
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [prefsProvider.overrideWithValue(prefs)],
    );
    addTearDown(container.dispose);
    return container;
  }

  PendingUpload queuedPhoto() => PendingUpload(
    id: '1',
    batchName: 'Queued Batch',
    fileName: 'cut-test.jpg',
    imageBytes: Uint8List.fromList([1, 2, 3, 4]),
    queuedAt: DateTime.now(),
  );

  test('a photo the classifier cannot reach is queued, not lost', () async {
    CacaoApi.client = buildMockClient(classifyStatus: 503);
    final container = await makeContainer();
    final notifier = container.read(pendingUploadsProvider.notifier);

    await notifier.enqueue(
      imageBytes: queuedPhoto().imageBytes,
      fileName: 'cut-test.jpg',
      batchName: 'Queued Batch',
      reason: 'CNN service is unavailable.',
    );

    final queue = container.read(pendingUploadsProvider);
    expect(queue, hasLength(1));
    expect(queue.single.batchName, 'Queued Batch');
    expect(queue.single.lastError, contains('unavailable'));
    expect(queue.single.permanent, isFalse);

    // Still down: the photo stays put and the attempt is recorded.
    expect(await notifier.flush(), 0);
    expect(container.read(pendingUploadsProvider), hasLength(1));
    expect(container.read(pendingUploadsProvider).single.attempts, 1);
  });

  test('the queue replays a photo once the service answers again', () async {
    final calls = <int>[];
    CacaoApi.client = buildMockClient(
      classifyStatus: 503,
      classifyCalls: calls,
    );
    final container = await makeContainer();
    final notifier = container.read(pendingUploadsProvider.notifier);

    await notifier.enqueue(
      imageBytes: queuedPhoto().imageBytes,
      fileName: 'cut-test.jpg',
      batchName: 'Queued Batch',
    );
    expect(await notifier.flush(), 0);
    expect(calls, hasLength(1));

    // Connectivity returns.
    CacaoApi.client = buildMockClient(classifyCalls: calls);

    expect(await notifier.flush(), 1);
    expect(container.read(pendingUploadsProvider), isEmpty);
    expect(calls, hasLength(2));
  });

  /// A container that already has a signed-in account, used to model a
  /// re-login on the same device.
  Future<ProviderContainer> signedInContainer({
    required AppUser user,
    required String token,
  }) {
    return makeContainer(
      seed: {
        'cacao_auth_token': token,
        'ACC_auth_user': jsonEncode(user.toJson()),
      },
    );
  }

  test(
    'a re-login that rotates the token still replays the same queue',
    () async {
      final calls = <int>[];
      CacaoApi.client = buildMockClient(
        classifyStatus: 503,
        classifyCalls: calls,
      );
      final farmer = AppUser.fromJson(_farmerJson);
      final container = await signedInContainer(
        user: farmer,
        token: 'old-token',
      );
      final notifier = container.read(pendingUploadsProvider.notifier);

      await notifier.enqueue(
        imageBytes: queuedPhoto().imageBytes,
        fileName: 'cut-test.jpg',
        batchName: 'Queued Before Re-login',
      );
      expect(await notifier.flush(), 0);

      // The account keeps its id, but the backend issues a brand-new token.
      await CacaoApi.saveToken('rotated-token');
      await container.read(authProvider.notifier).signIn(farmer);

      CacaoApi.client = buildMockClient(classifyCalls: calls);
      expect(await notifier.flush(), 1);
      expect(container.read(pendingUploadsProvider), isEmpty);
    },
  );

  test('a re-login cannot replay another account\'s queue', () async {
    CacaoApi.client = buildMockClient(classifyStatus: 503);
    final first = AppUser.fromJson(_farmerJson);
    final container = await signedInContainer(
      user: first,
      token: 'first-token',
    );
    final notifier = container.read(pendingUploadsProvider.notifier);

    await notifier.enqueue(
      imageBytes: queuedPhoto().imageBytes,
      fileName: 'cut-test.jpg',
      batchName: 'First Farmer Batch',
    );
    expect(await notifier.flush(), 0);

    // A different account signs in on the same device.
    final second = AppUser(
      id: '2',
      name: 'Second Farmer',
      email: 'second@example.com',
    );
    await CacaoApi.saveToken('second-token');
    await container.read(authProvider.notifier).signIn(second);

    CacaoApi.client = buildMockClient();
    expect(await notifier.flush(), 0);
    expect(container.read(pendingUploadsProvider), hasLength(1));
    expect(
      container.read(pendingUploadsProvider).single.batchName,
      'First Farmer Batch',
    );
  });

  test('owner matching prefers the stable account id over the token', () {
    PendingUpload item({String? ownerId, String? ownerKey}) => PendingUpload(
      id: 'x',
      batchName: 'Batch',
      fileName: 'cut-test.jpg',
      imageBytes: Uint8List(0),
      queuedAt: DateTime(2026),
      ownerId: ownerId,
      ownerKey: ownerKey,
    );

    // Same account, freshly rotated token: the queue still belongs to it.
    expect(
      pendingUploadBelongsToOwner(
        item(ownerId: '1', ownerKey: 'old'),
        const PendingUploadOwner(userId: '1', tokenKey: 'new'),
      ),
      isTrue,
    );
    // Different account never inherits it, even with a colliding fingerprint.
    expect(
      pendingUploadBelongsToOwner(
        item(ownerId: '1', ownerKey: 'shared'),
        const PendingUploadOwner(userId: '2', tokenKey: 'shared'),
      ),
      isFalse,
    );
    // Legacy token-only entries still require the same token.
    expect(
      pendingUploadBelongsToOwner(
        item(ownerKey: 'old'),
        const PendingUploadOwner(userId: '1', tokenKey: 'new'),
      ),
      isFalse,
    );
    expect(
      pendingUploadBelongsToOwner(
        item(ownerKey: 'old'),
        const PendingUploadOwner(userId: '1', tokenKey: 'old'),
      ),
      isTrue,
    );
    // Legacy unbound entries replay whenever a session is present.
    expect(
      pendingUploadBelongsToOwner(
        item(),
        const PendingUploadOwner(userId: '1'),
      ),
      isTrue,
    );
  });

  test('an expired session keeps the photo queued for re-login', () async {
    CacaoApi.client = buildMockClient(classifyStatus: 401);
    final farmer = AppUser.fromJson(_farmerJson);
    final container = await signedInContainer(
      user: farmer,
      token: 'expired-token',
    );
    final notifier = container.read(pendingUploadsProvider.notifier);

    await notifier.enqueue(
      imageBytes: queuedPhoto().imageBytes,
      fileName: 'cut-test.jpg',
      batchName: 'Expired Session Batch',
    );
    await notifier.flush();

    // An expired token is recoverable, so the photo is not rejected forever.
    expect(container.read(pendingUploadsProvider), hasLength(1));
    expect(container.read(pendingUploadsProvider).single.permanent, isFalse);

    // Re-login issues working credentials and the photo goes through.
    await CacaoApi.saveToken('fresh-token');
    await container.read(authProvider.notifier).signIn(farmer);
    CacaoApi.client = buildMockClient();

    expect(await notifier.flush(), 1);
    expect(container.read(pendingUploadsProvider), isEmpty);
  });

  test(
    'a photo the classifier cannot read is rejected, not replayed',
    () async {
      CacaoApi.client = buildMockClient(classifyStatus: 400);
      final container = await makeContainer();
      final notifier = container.read(pendingUploadsProvider.notifier);

      await notifier.enqueue(
        imageBytes: queuedPhoto().imageBytes,
        fileName: 'cut-test.jpg',
        batchName: 'Unreadable Batch',
        reason: 'CNN service could not read the image.',
      );
      await notifier.flush();

      final queue = container.read(pendingUploadsProvider);
      expect(queue, hasLength(1));
      expect(queue.single.permanent, isTrue);
      expect(queue.single.lastError, contains('could not read'));

      // Flushing again leaves it alone rather than spinning on a photo that
      // would fail identically forever.
      expect(await notifier.flush(), 0);
      expect(container.read(pendingUploadsProvider), hasLength(1));
    },
  );

  test('the queue is still there after the app restarts', () async {
    CacaoApi.client = buildMockClient(classifyStatus: 503);

    SharedPreferences.setMockInitialValues({});
    final first = await SharedPreferences.getInstance();
    final before = ProviderContainer(
      overrides: [prefsProvider.overrideWithValue(first)],
    );
    addTearDown(before.dispose);

    await before
        .read(pendingUploadsProvider.notifier)
        .enqueue(
          imageBytes: Uint8List.fromList([9, 9, 9]),
          fileName: 'cut-test.jpg',
          batchName: 'Survives Restart',
        );

    final stored = first.getString('pending_uploads');
    expect(stored, isNotNull, reason: 'the queue has to reach local storage');

    final after = await makeContainer(seed: {'pending_uploads': stored!});
    await after.read(pendingUploadsProvider.notifier).ready();

    final queue = after.read(pendingUploadsProvider);
    expect(queue.single.batchName, 'Survives Restart');
    expect(queue.single.imageBytes, [9, 9, 9]);
  });

  testWidgets('the upload screen shows a pending photo instead of losing it', (
    tester,
  ) async {
    CacaoApi.client = buildMockClient(classifyStatus: 503);
    useWideScreen(tester);
    await pumpApp(tester);
    await fillAndSubmitLogin(tester);

    await tester.tap(find.text('Classify Beans').first);
    await tester.pumpAndSettle();

    final container = ProviderScope.containerOf(
      tester.element(find.byType(MaterialApp)),
    );
    // A real 1x1 PNG, since the panel renders the queued photo's thumbnail.
    final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhf'
      'DwAChwGA60e6kgAAAABJRU5ErkJggg==',
    );
    await container
        .read(pendingUploadsProvider.notifier)
        .enqueue(
          imageBytes: png,
          fileName: 'cut-test.png',
          batchName: 'Queued While Offline',
          reason: 'CNN service is unavailable.',
        );
    await tester.pumpAndSettle();

    // "show a clear offline/pending status to the user".
    expect(find.text('Pending Uploads'), findsOneWidget);
    expect(find.text('Queued While Offline'), findsOneWidget);
    expect(find.textContaining('waiting for the classifier'), findsOneWidget);
    expect(find.text('Retry now'), findsOneWidget);

    // The farmer keeps the last word - nothing is dropped automatically.
    expect(find.byIcon(Icons.delete_outline), findsOneWidget);
  });

  test('roleLabel keeps retired audit labels readable without supporting them', () {
    expect(roleLabel('farmer'), 'Farmer');
    expect(roleLabel('cooperative_staff'), 'Staff');
    expect(roleLabel('Cooperative Staff'), 'Staff');
    expect(roleLabel('buyer'), 'Buyer');
    expect(roleLabel('agricultural_extension_worker'), 'Extension Worker');
    expect(roleLabel('Extension Worker'), 'Extension Worker');
    expect(roleLabel('administrator'), 'Admin');
    expect(roleLabel('anything-else'), 'Farmer');

    expect(kRoleLabels, ['Farmer', 'Admin']);
  });

  test('roleSlug maps the supported labels to backend slugs', () {
    expect(roleSlug('Farmer'), 'farmer');
    expect(roleSlug('Admin'), 'admin');
  });

  test('the role catalogue exposes only Farmer and Admin', () async {
    CacaoApi.client = buildMockClient();

    final roles = await CacaoApi.fetchRoles();

    expect(roles.map((row) => row['name']).toList(), ['farmer', 'admin']);
  });

  test('only Farmer and Admin roles open a portal', () {
    AppUser user(String role) => AppUser(
      id: '1',
      name: 'Test Account',
      email: 'test@example.com',
      role: role,
    );

    expect(buildPortal(user('Farmer')), isA<FarmerDashboard>());
    expect(buildPortal(user('Admin')), isA<AdminDashboard>());
    for (final retired in ['staff', 'buyer', 'extension_worker']) {
      expect(
        () => buildPortal(user(retired)),
        throwsA(isA<UnsupportedError>()),
      );
    }
  });

  test('updateUserRole PATCHes the backend with the role slug', () async {
    CacaoApi.client = buildMockClient();

    final body = await CacaoApi.updateUserRole(6, roleSlug('Farmer'));

    expect((body['user'] as Map)['role'], 'farmer');
  });

  testWidgets('the farmer dashboard reads batches and trends from the server', (
    tester,
  ) async {
    useWideScreen(tester);
    await pumpApp(tester);

    await fillAndSubmitLogin(tester);
    await tester.pumpAndSettle();

    // From GET /api/batches.
    expect(find.text('North Plot Batch'), findsWidgets);

    // The trend card is built from the same saved batches, not a second
    // fabricated source. Old fixture dates require the all-time range.
    expect(find.text('Classification Trends'), findsOneWidget);
    await tester.ensureVisible(find.text('All Time'));
    await tester.tap(find.text('All Time'));
    await tester.pumpAndSettle();
    expect(find.text('2 classifications across your history'), findsOneWidget);
    expect(find.text('Well-Fermented'), findsWidgets);
    expect(find.text('Over-Fermented'), findsWidgets);
  });

  testWidgets('admin login opens the admin portal with backend users', (
    tester,
  ) async {
    useWideScreen(tester);
    CacaoApi.client = buildMockClient(user: _adminJson);
    await pumpApp(tester);

    await fillAndSubmitLogin(tester);

    expect(find.text('Dashboard Overview'), findsWidgets);
    expect(find.text('User Administration'), findsWidgets);
    expect(find.text('Classification Records'), findsWidgets);
    expect(find.text('Classify Beans'), findsNothing);

    // Open User Administration - the list must come from GET /api/admin/users.
    await tester.tap(find.text('User Administration').first);
    await tester.pumpAndSettle();

    expect(find.text('Cacao Admin'), findsWidgets);
    expect(find.text('Rico Respecia'), findsWidgets);
  });

  testWidgets(
    'Admin appearance setting applies all modes across Admin pages and follows OS brightness',
    (tester) async {
      useWideScreen(tester);
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      CacaoApi.client = buildMockClient(user: _adminJson);
      await pumpApp(tester, seedPrefs: const {'ACC_theme': 'light'});
      await fillAndSubmitLogin(tester, email: 'admin@example.com');
      final prefs = await SharedPreferences.getInstance();

      ThemeData adminTheme() =>
          Theme.of(tester.element(find.byType(DashboardShell)));
      Brightness adminBrightness() => adminTheme().brightness;

      Future<void> selectMode(String label) async {
        await tester.tap(find.byTooltip('Appearance Settings'));
        await tester.pumpAndSettle();
        await tester.tap(find.text(label).last);
        await tester.pumpAndSettle();
      }

      expect(adminBrightness(), Brightness.light);
      await selectMode('Dark Mode');
      expect(adminBrightness(), Brightness.dark);
      expect(prefs.getString('ACC_theme'), 'dark');

      for (final page in [
        'User Administration',
        'Batch Records Management',
        'Classification Records',
        'Account Settings',
      ]) {
        await tester.tap(find.text(page).first);
        await tester.pumpAndSettle();
        expect(adminBrightness(), Brightness.dark);
      }

      await tester.tap(find.text('User Administration').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Activity Log').last);
      await tester.pumpAndSettle();
      expect(adminBrightness(), Brightness.dark);

      await selectMode('System Default');
      expect(adminBrightness(), Brightness.dark);
      expect(adminTheme().extension<AppPalette>()?.cocoa, isTrue);
      expect(prefs.getString('ACC_theme'), 'system');

      for (final page in [
        'Dashboard Overview',
        'User Administration',
        'Batch Records Management',
        'Classification Records',
        'Account Settings',
      ]) {
        await tester.tap(find.text(page).first);
        await tester.pumpAndSettle();
        expect(adminBrightness(), Brightness.dark);
        expect(adminTheme().extension<AppPalette>()?.cocoa, isTrue);
      }

      await tester.tap(find.text('User Administration').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Activity Log').last);
      await tester.pumpAndSettle();

      tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      await tester.pumpAndSettle();
      expect(adminBrightness(), Brightness.dark);
      expect(adminTheme().extension<AppPalette>()?.cocoa, isTrue);

      await selectMode('Light Mode');
      expect(adminBrightness(), Brightness.light);
      expect(prefs.getString('ACC_theme'), 'light');
    },
  );

  testWidgets('classification details show only the opened batch records', (
    tester,
  ) async {
    final detailCalls = <String>[];
    CacaoApi.client = buildMockClient(
      user: _adminJson,
      batchDetailCalls: detailCalls,
    );
    useWideScreen(tester);
    await pumpApp(tester);
    await fillAndSubmitLogin(tester, email: 'admin@example.com');

    await tester.tap(find.text('Classification Records').first);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('View Record').first);
    await tester.tap(find.text('View Record').first);
    await tester.pumpAndSettle();

    final dialog = find.byType(Dialog);
    expect(dialog, findsOneWidget);
    expect(
      find.descendant(
        of: dialog,
        matching: exactText('Classification Details'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: dialog,
        matching: exactText('North plot batch notes: dried for two days.'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: dialog,
        matching: exactText('North plot cut test has an even brown crumb.'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: dialog,
        matching: exactText('North plot beans meet the quality target.'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: dialog, matching: exactText('Valid cut-test image')),
      findsOneWidget,
    );

    expect(
      find.descendant(
        of: dialog,
        matching: exactText('South plot batch notes: late harvest.'),
      ),
      findsNothing,
    );
    expect(
      find.descendant(of: dialog, matching: exactText('Ashley Cuarenta')),
      findsNothing,
    );
    expect(detailCalls, ['7']);
  });

  testWidgets(
    'Admin classification records include Pending batches without counting them as completed',
    (tester) async {
      useWideScreen(tester);
      CacaoApi.client = buildMockClient(
        user: _adminJson,
        batches: [_batchJson, _riskyBatchJson, _pendingBatchJson],
      );
      await pumpApp(tester);
      await fillAndSubmitLogin(tester, email: 'admin@example.com');

      await tester.tap(find.text('Classification Records').first);
      await tester.pumpAndSettle();

      expect(find.text('Completed Classifications'), findsOneWidget);
      expect(find.text('2'), findsOneWidget);
      expect(find.text('Pending North Plot Batch'), findsOneWidget);
      expect(find.text('Awaiting classification'), findsOneWidget);

      final statusFilter = find.byKey(
        const ValueKey('classification-status-filter'),
      );
      expect(statusFilter, findsOneWidget);
      await tester.tap(statusFilter);
      await tester.pumpAndSettle();

      expect(find.text('All Statuses'), findsWidgets);
      expect(find.text('Classified'), findsWidgets);
      expect(find.text('Pending'), findsWidgets);

      await tester.tap(find.text('Pending').last);
      await tester.pumpAndSettle();

      expect(find.text('Pending North Plot Batch'), findsOneWidget);
      expect(find.text('Awaiting classification'), findsOneWidget);
      expect(find.text('North Plot Batch'), findsNothing);
      expect(find.text('2'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Admin classification records scroll horizontally and keep thumbnails and pagination accessible',
    (tester) async {
      useWideScreen(tester);
      final batches = List.generate(
        12,
        (index) => <String, dynamic>{
          'id': 100 + index,
          'name': 'Classification record $index',
          'status': 'Classified',
          'created_at': '2026-11-01T09:00:00',
          'last_classification_at': '2026-11-01T09:05:00',
          'farmer': 'Producer $index',
          'record_count': 1,
          'latest_stage': 'well_fermented',
          'latest_confidence': 0.87,
          'latest_filename': 'cut-test-$index.jpg',
          if (index == 0) 'latest_image_url': '/uploads/cut-test-0.jpg',
        },
      );
      CacaoApi.client = buildMockClient(user: _adminJson, batches: batches);
      await pumpApp(tester);
      await fillAndSubmitLogin(tester, email: 'admin@example.com');
      await tester.tap(find.text('Classification Records').first);
      await tester.pumpAndSettle();

      tester.view.physicalSize = const Size(390, 844);
      await tester.pumpAndSettle();

      final horizontalTable = find.byWidgetPredicate(
        (widget) =>
            widget is SingleChildScrollView &&
            widget.scrollDirection == Axis.horizontal &&
            widget.controller != null,
      );
      expect(horizontalTable, findsOneWidget);
      final tableScrollView = tester.widget<SingleChildScrollView>(
        horizontalTable,
      );
      final controller = tableScrollView.controller!;
      expect(controller.position.maxScrollExtent, greaterThan(0));
      expect(find.byType(Image), findsWidgets);

      controller.jumpTo(controller.position.maxScrollExtent);
      await tester.pumpAndSettle();
      final viewport = tester.getRect(horizontalTable);
      expect(tester.getRect(find.text('ACTIONS')).overlaps(viewport), isTrue);

      await tester.ensureVisible(find.byTooltip('Next Page'));
      await tester.tap(find.byTooltip('Next Page'));
      await tester.pumpAndSettle();
      expect(find.text('Showing 11–12 of 12'), findsOneWidget);
      expect(find.text('Classification record 10'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Admin Activity Log displays records fetched from its API', (
    tester,
  ) async {
    useWideScreen(tester);
    CacaoApi.client = buildMockClient(
      user: _adminJson,
      activityRows: [
        {
          'id': 1,
          'user_name': 'Rico Respecia',
          'user_role': 'farmer',
          'action': 'Batch submitted',
          'details': 'Batch ID: 11',
          'created_at': DateTime.now().toIso8601String(),
        },
        {
          'id': 2,
          'user_name': 'Cacao Admin',
          'user_role': 'admin',
          'action': 'Account status changed',
          'details': 'Account ID: 12; status: inactive',
          'created_at': DateTime.now()
              .subtract(const Duration(days: 1))
              .toIso8601String(),
        },
      ],
    );
    await pumpApp(tester);
    await fillAndSubmitLogin(tester, email: 'admin@example.com');

    await tester.tap(find.text('User Administration').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Activity Log').last);
    await tester.pumpAndSettle();

    expect(find.text('Batch submitted'), findsOneWidget);
    expect(find.text('Actor: Rico Respecia'), findsOneWidget);
    expect(find.text('Role: Farmer'), findsOneWidget);
    expect(find.text('Batch ID: 11'), findsOneWidget);

    final search = find.byWidgetPredicate(
      (widget) =>
          widget is TextField &&
          widget.decoration?.hintText ==
              'Search actor, action, or affected record',
    );
    expect(search, findsOneWidget);
    await tester.enterText(search, 'Account status changed');
    await tester.pumpAndSettle();
    expect(find.text('Account status changed'), findsWidgets);
    expect(find.text('Batch submitted'), findsNothing);

    await tester.enterText(search, '');
    await tester.pumpAndSettle();
    final roleFilter = find.byKey(const ValueKey('activity-role-filter'));
    await tester.tap(roleFilter);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Farmer').last);
    await tester.pumpAndSettle();
    expect(find.text('Batch submitted'), findsOneWidget);
    expect(find.text('Account status changed'), findsNothing);

    await tester.tap(find.text('Clear Filters'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Any Date'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text('Batch submitted'), findsOneWidget);
    expect(find.text('Account status changed'), findsNothing);
  });

  testWidgets('Admin Activity Log has a real empty state for no records', (
    tester,
  ) async {
    useWideScreen(tester);
    CacaoApi.client = buildMockClient(user: _adminJson, activityRows: const []);
    await pumpApp(tester);
    await fillAndSubmitLogin(tester, email: 'admin@example.com');

    await tester.tap(find.text('User Administration').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Activity Log').last);
    await tester.pumpAndSettle();

    expect(find.text('No activity has been recorded yet.'), findsOneWidget);
  });

  testWidgets('classification details keep the full saved AI assessment', (
    tester,
  ) async {
    const longQualityNotes =
        'The cut surface is an even rich brown across the whole sample. '
        'No visible mould or insect damage was present. The beans have the '
        'expected chocolate aroma and a clean break, so this batch remains '
        'within the accepted fermentation standard for this cooperative.';
    final batch = Batch(
      id: '7',
      name: 'North Plot Batch',
      fileName: 'cut-test-001.jpg',
      status: 'Classified',
      stage: 'well_fermented',
      confidence: 0.84,
      qualityNotes: longQualityNotes,
      recommendation: 'Continue the current drying schedule.',
      batchNotes: 'Saved operator notes for the north plot.',
      createdAt: DateTime.parse('2026-10-14T09:00:00'),
      classifiedAt: DateTime.parse('2026-10-14T09:05:00'),
      farmer: 'Rico Respecia',
      recordCount: 3,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => FilledButton(
              onPressed: () => showClassificationDetailsDialog(
                context,
                batch,
                onOpenBatch: () {},
                detailLoader: (batchId) async {
                  expect(batchId, '7');
                  return {
                    'id': '7',
                    'batch_notes': 'Saved operator notes for the north plot.',
                    'records': [
                      {
                        'image_url': '',
                        'validation': {
                          'valid': false,
                          'detail': 'Cut-test photo was rejected.',
                        },
                      },
                    ],
                  };
                },
              ),
              child: const Text('Open details'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open details'));
    await tester.pumpAndSettle();

    expect(exactText(longQualityNotes), findsOneWidget);
    expect(exactText('Saved operator notes for the north plot.'), findsWidgets);
    expect(
      exactText('Image rejected: Cut-test photo was rejected.'),
      findsOneWidget,
    );
  });

  testWidgets('wrong password shows the backend error and stays signed out', (
    tester,
  ) async {
    useWideScreen(tester);
    CacaoApi.client = buildMockClient(failLogin: true);
    await pumpApp(tester);

    await fillAndSubmitLogin(tester, password: 'nope');

    expect(find.text('Incorrect email or password.'), findsOneWidget);
    expect(find.text('Dashboard'), findsNothing);
    expect(find.text('Login'), findsWidgets);
  });

  testWidgets('register creates the account and returns to login', (
    tester,
  ) async {
    useWideScreen(tester);
    CacaoApi.client = buildMockClient(user: _farmerJson);
    await pumpApp(tester);

    await tester.tap(find.text('Login').first);
    await tester.pumpAndSettle();

    await tester.tap(
      find
          .ancestor(
            of: find.text('Register').first,
            matching: find.byType(InkWell),
          )
          .first,
    );
    await tester.pumpAndSettle();

    final fields = find.byType(TextField);
    expect(fields, findsNWidgets(9));
    await tester.enterText(fields.at(0), 'Rico Respecia');
    await tester.enterText(fields.at(1), 'rico@example.com');
    await tester.enterText(fields.at(2), '09171234567');
    await tester.enterText(fields.at(3), 'House 1, Barangay 2, Municipality 3');
    await tester.enterText(fields.at(4), 'North Plot Farm');
    await tester.enterText(
      fields.at(5),
      'Barangay 2, Municipality 3, Province 4',
    );
    await tester.enterText(fields.at(6), '5');
    await tester.enterText(fields.at(7), 'password123');
    await tester.enterText(fields.at(8), 'password123');

    await tester.ensureVisible(find.byType(CheckboxListTile));
    await tester.tap(find.byType(CheckboxListTile));
    await tester.pumpAndSettle();

    final createButton = find.widgetWithText(FilledButton, 'Create Account');
    await tester.ensureVisible(createButton);
    await tester.tap(createButton);
    await tester.pumpAndSettle();

    expect(find.text('Account created! Please log in.'), findsOneWidget);
    expect(find.text('Dashboard'), findsNothing);
  });

  testWidgets('valid persisted farmer session is validated before dashboard', (
    tester,
  ) async {
    useWideScreen(tester);
    final profileCalls = <int>[];
    CacaoApi.client = buildMockClient(profileCalls: profileCalls);
    await pumpApp(
      tester,
      seedPrefs: {
        'ACC_auth_user': jsonEncode({
          'id': '1',
          'name': 'Rico Respecia',
          'email': 'rico@example.com',
          'role': 'Farmer',
          'status': 'Active',
        }),
        'cacao_auth_token': 'stored-token',
      },
    );

    expect(profileCalls, isNotEmpty);
    expect(find.text('Dashboard'), findsWidgets);
    expect(find.text('Classify Beans'), findsWidgets);
    expect(find.text('Login'), findsNothing);
  });

  testWidgets('valid persisted admin session restores admin dashboard', (
    tester,
  ) async {
    useWideScreen(tester);
    CacaoApi.client = buildMockClient(
      user: _adminJson,
      profileUser: _adminJson,
    );
    await pumpApp(
      tester,
      seedPrefs: {
        'ACC_auth_user': jsonEncode({
          'id': '5',
          'name': 'Cacao Admin',
          'email': 'admin@example.com',
          'role': 'Admin',
          'status': 'Active',
        }),
        'cacao_auth_token': 'stored-token',
      },
    );

    expect(find.text('Dashboard Overview'), findsWidgets);
    expect(find.text('User Administration'), findsWidgets);
    expect(find.text('Login'), findsNothing);
  });

  testWidgets('invalid persisted session is cleared and stays on landing', (
    tester,
  ) async {
    useWideScreen(tester);
    CacaoApi.client = buildMockClient(profileStatus: 401);
    await pumpApp(
      tester,
      seedPrefs: {
        'ACC_auth_user': jsonEncode({
          'id': '1',
          'name': 'Rico Respecia',
          'email': 'rico@example.com',
          'role': 'Farmer',
          'status': 'Active',
        }),
        'cacao_auth_token': 'stored-token',
      },
    );

    expect(find.text('Dashboard'), findsNothing);
    expect(find.text('Login'), findsWidgets);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('ACC_auth_user'), isNull);
    expect(prefs.getString('cacao_auth_token'), isNull);
  });

  testWidgets('expired or revoked session (401) is rejected on startup', (
    tester,
  ) async {
    useWideScreen(tester);
    CacaoApi.client = buildMockClient(profileStatus: 401);
    await pumpApp(
      tester,
      seedPrefs: {
        'ACC_auth_user': jsonEncode({
          'id': '1',
          'name': 'Rico Respecia',
          'email': 'rico@example.com',
          'role': 'Farmer',
          'status': 'Active',
        }),
        'cacao_auth_token': 'expired-token',
      },
    );

    expect(find.text('Dashboard'), findsNothing);
    expect(find.text('Verifying Session'), findsNothing);
    expect(find.text('Login'), findsWidgets);
  });

  testWidgets(
    'backend unavailable during restore shows retry and keeps token',
    (tester) async {
      useWideScreen(tester);
      CacaoApi.client = buildMockClient(profileUnavailable: true);
      SharedPreferences.setMockInitialValues({
        'ACC_auth_user': jsonEncode({
          'id': '1',
          'name': 'Rico Respecia',
          'email': 'rico@example.com',
          'role': 'Farmer',
          'status': 'Active',
        }),
        'cacao_auth_token': 'stored-token',
      });
      final prefs = await SharedPreferences.getInstance();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [prefsProvider.overrideWithValue(prefs)],
          child: const CacaoGradeApp(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Session Verification Unavailable'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      expect(find.text('Dashboard'), findsNothing);
      expect(prefs.getString('cacao_auth_token'), 'stored-token');
      expect(prefs.getString('ACC_auth_user'), isNotNull);
    },
  );

  testWidgets('startup without persisted token does not call validation', (
    tester,
  ) async {
    useWideScreen(tester);
    final profileCalls = <int>[];
    CacaoApi.client = buildMockClient(profileCalls: profileCalls);
    await pumpApp(tester);

    expect(profileCalls, isEmpty);
    expect(find.text('Login'), findsWidgets);
    expect(find.text('Verifying Session'), findsNothing);
  });

  testWidgets('no dashboard flash before authentication validation completes', (
    tester,
  ) async {
    useWideScreen(tester);
    CacaoApi.client = buildMockClient(
      profileDelay: const Duration(milliseconds: 200),
    );
    SharedPreferences.setMockInitialValues({
      'ACC_auth_user': jsonEncode({
        'id': '1',
        'name': 'Rico Respecia',
        'email': 'rico@example.com',
        'role': 'Farmer',
        'status': 'Active',
      }),
      'cacao_auth_token': 'stored-token',
    });
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [prefsProvider.overrideWithValue(prefs)],
        child: const CacaoGradeApp(),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('Verifying Session'), findsOneWidget);
    expect(find.text('Dashboard'), findsNothing);

    await tester.pumpAndSettle();
    expect(find.text('Dashboard'), findsWidgets);
  });

  testWidgets('login during validation wins over stale restore result', (
    tester,
  ) async {
    useWideScreen(tester);
    CacaoApi.client = buildMockClient(
      profileDelay: const Duration(milliseconds: 200),
      profileStatus: 401,
    );
    SharedPreferences.setMockInitialValues({
      'ACC_auth_user': jsonEncode({
        'id': '1',
        'name': 'Old User',
        'email': 'old@example.com',
        'role': 'Farmer',
        'status': 'Active',
      }),
      'cacao_auth_token': 'stale-token',
    });
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [prefsProvider.overrideWithValue(prefs)],
        child: const CacaoGradeApp(),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('Verifying Session'), findsOneWidget);

    final container = ProviderScope.containerOf(
      tester.element(find.byType(MaterialApp)),
    );
    await container
        .read(authProvider.notifier)
        .signIn(CacaoApi.userFromApi(_adminJson));
    await tester.pumpAndSettle();

    expect(find.text('Dashboard Overview'), findsWidgets);
    expect(find.text('Login'), findsNothing);
  });

  testWidgets('logout during validation prevents stale session restoration', (
    tester,
  ) async {
    useWideScreen(tester);
    CacaoApi.client = buildMockClient(
      profileDelay: const Duration(milliseconds: 200),
      profileUser: _farmerJson,
    );
    SharedPreferences.setMockInitialValues({
      'ACC_auth_user': jsonEncode({
        'id': '1',
        'name': 'Rico Respecia',
        'email': 'rico@example.com',
        'role': 'Farmer',
        'status': 'Active',
      }),
      'cacao_auth_token': 'stored-token',
    });
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [prefsProvider.overrideWithValue(prefs)],
        child: const CacaoGradeApp(),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('Verifying Session'), findsOneWidget);

    final container = ProviderScope.containerOf(
      tester.element(find.byType(MaterialApp)),
    );
    await container.read(authProvider.notifier).signOut();
    await tester.pumpAndSettle();

    expect(find.text('Dashboard'), findsNothing);
    expect(find.text('Login'), findsWidgets);
    expect(prefs.getString('ACC_auth_user'), isNull);
  });

  test(
    'password reset APIs use public endpoints and create no session',
    () async {
      SharedPreferences.setMockInitialValues({});
      final calls = <Map<String, dynamic>>[];
      CacaoApi.client = buildMockClient(resetCalls: calls);

      final request = await CacaoApi.requestPasswordReset(
        email: 'unknown@example.com',
      );
      expect(
        request['message'],
        'If an account exists for that email, a reset link has been sent.',
      );

      final reset = await CacaoApi.resetPassword(
        token: 'raw-reset-token',
        newPassword: 'new-password',
        confirmPassword: 'new-password',
      );
      expect(reset['message'], 'Password updated successfully.');

      expect(calls.map((call) => call['path']).toList(), [
        '/api/auth/forgot-password',
        '/api/auth/reset-password',
      ]);
      expect(calls.first['body'], {'email': 'unknown@example.com'});
      expect(calls.last['body'], {
        'token': 'raw-reset-token',
        'new_password': 'new-password',
        'confirm_password': 'new-password',
      });

      // The fake endpoints return a decoy token. A public reset response must
      // never be treated as a login response and stored as a session.
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('cacao_auth_token'), isNull);
    },
  );

  testWidgets('forgot password shows one generic confirmation', (tester) async {
    final calls = <Map<String, dynamic>>[];
    CacaoApi.client = buildMockClient(resetCalls: calls);
    useWideScreen(tester);
    await pumpApp(tester);

    await tester.tap(find.text('Login').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Forgot password?'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byType(TextField).first,
      'no-such-account@example.com',
    );
    await tester.tap(
      find.widgetWithText(FilledButton, 'Send Reset Instructions'),
    );
    await tester.pumpAndSettle();

    expect(calls, hasLength(1));
    expect(calls.single['path'], '/api/auth/forgot-password');
    expect(calls.single['body'], {'email': 'no-such-account@example.com'});
    expect(
      find.text(
        'If an account exists for that email, a reset link has been sent.',
      ),
      findsOneWidget,
    );

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('cacao_auth_token'), isNull);
  });

  testWidgets('reset throttling shows only the generic rate-limit message', (
    tester,
  ) async {
    final calls = <Map<String, dynamic>>[];
    CacaoApi.client = buildMockClient(resetCalls: calls, resetStatus: 429);
    useWideScreen(tester);
    await pumpApp(tester);

    await tester.tap(find.text('Login').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Forgot password?'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).first, 'rico@example.com');
    await tester.tap(
      find.widgetWithText(FilledButton, 'Send Reset Instructions'),
    );
    await tester.pumpAndSettle();

    expect(calls, hasLength(1));
    expect(
      find.text('Too many requests. Please try again later.'),
      findsOneWidget,
    );
    expect(
      find.text(
        'If an account exists for that email, a reset link has been sent.',
      ),
      findsNothing,
    );

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('cacao_auth_token'), isNull);
  });

  testWidgets('reset completion posts the token and returns to login', (
    tester,
  ) async {
    final calls = <Map<String, dynamic>>[];
    CacaoApi.client = buildMockClient(resetCalls: calls);
    useWideScreen(tester);
    await pumpApp(tester);

    await tester.tap(find.text('Login').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Forgot password?'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Already have a reset token?'));
    await tester.pumpAndSettle();

    final fields = find.byType(TextField);
    expect(fields, findsNWidgets(3));
    await tester.enterText(fields.at(0), 'pasted-reset-token');
    await tester.enterText(fields.at(1), 'brand-new-password');
    await tester.enterText(fields.at(2), 'brand-new-password');
    await tester.tap(find.widgetWithText(FilledButton, 'Update Password'));
    await tester.pumpAndSettle();

    expect(calls, hasLength(1));
    expect(calls.single['path'], '/api/auth/reset-password');
    expect(calls.single['body'], {
      'token': 'pasted-reset-token',
      'new_password': 'brand-new-password',
      'confirm_password': 'brand-new-password',
    });
    expect(
      find.text('Password updated. Please log in with your new password.'),
      findsOneWidget,
    );

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('cacao_auth_token'), isNull);
  });

  testWidgets('log out returns to the landing page', (tester) async {
    useWideScreen(tester);
    await pumpApp(tester);

    await fillAndSubmitLogin(tester);
    expect(find.text('Dashboard'), findsWidgets);

    await tester.tap(find.text('Log out'));
    await tester.pumpAndSettle();

    expect(find.text('Dashboard'), findsNothing);
    expect(find.text('Login'), findsWidgets);
  });
}
