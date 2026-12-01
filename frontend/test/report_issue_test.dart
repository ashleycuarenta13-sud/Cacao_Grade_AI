import 'dart:async';
import 'dart:convert';

import 'package:cacao/models/models.dart';
import 'package:cacao/providers/state.dart';
import 'package:cacao/screens/report/report_form_screen.dart';
import 'package:cacao/services/api_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_backend.dart';

Map<String, dynamic> _savedReport({
  int id = 42,
  String status = 'Open',
  String title = 'Wrong grade for batch',
  String createdAt = '2026-12-01T08:30:00Z',
}) {
  return {
    'id': id,
    'farmer_id': 7,
    'title': title,
    'category': 'Wrong Grade Result',
    'location': 'North Plot',
    'description': 'The saved cut test does not match the returned grade.',
    'status': status,
    'created_at': createdAt,
    'updated_at': createdAt,
  };
}

http.Response _jsonResponse(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json'},
);

http.Response _reportsResponse(
  List<Map<String, dynamic>> rows, [
  int status = 200,
]) => _jsonResponse(
  status == 200
      ? {'status': 'success', 'count': rows.length, 'data': rows}
      : {'detail': 'Your reports could not be loaded.'},
  status,
);

Future<void> _pumpReport(WidgetTester tester, {double width = 1200}) async {
  tester.view.physicalSize = Size(width, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  // The screen watches myIssueReportsProvider, which keys its cache on the
  // signed-in account, so the test supplies the same preferences the app does.
  final prefs = await SharedPreferences.getInstance();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [prefsProvider.overrideWithValue(prefs)],
      child: const MaterialApp(home: ReportFormScreen()),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tapSubmit(WidgetTester tester) async {
  final button = find.byType(FilledButton);
  await tester.ensureVisible(button);
  await tester.pump();
  await tester.tap(button);
}

Future<void> _fillValidForm(WidgetTester tester) async {
  final fields = find.byType(TextFormField);
  await tester.enterText(fields.at(0), 'Wrong grade for batch');
  await tester.enterText(fields.at(1), 'North Plot');
  await tester.enterText(
    fields.at(2),
    'The saved cut test does not match the returned grade.',
  );

  await tester.tap(find.byType(DropdownButtonFormField<String>));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Wrong Grade Result').last);
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({
      'cacao_auth_token': 'farmer-test-token',
      'ACC_auth_user': jsonEncode(
        const AppUser(
          id: '7',
          name: 'Test Farmer',
          email: 'farmer@example.com',
        ).toJson(),
      ),
    });
  });

  tearDown(() {
    CacaoApi.client = CacaoApi.newClient();
  });

  test('IssueReport maps backend snake_case fields', () {
    final report = IssueReport.fromJson(_savedReport(status: 'In Progress'));

    expect(report.id, 42);
    expect(report.farmerId, 7);
    expect(report.status, 'In Progress');
    expect(report.description, contains('saved cut test'));
  });

  test(
    'Admin status update uses PATCH and sends the authenticated token',
    () async {
      http.Request? seen;
      CacaoApi.client = fakeBackend((request) async {
        seen = request;
        return _jsonResponse({
          'status': 'success',
          'data': _savedReport(status: 'Resolved'),
        });
      });

      final data = await CacaoApi.updateIssueReportStatus(42, 'Resolved');

      expect(data['data']['status'], 'Resolved');
      expect(seen?.method, 'PATCH');
      expect(seen?.url.path, '/api/admin/reports/issues/42/status');
      expect(seen?.headers['authorization'], 'Bearer farmer-test-token');
      expect(jsonDecode(seen!.body)['status'], 'Resolved');
    },
  );

  testWidgets('submit tab has no redundant recent panel but keeps My Reports', (
    tester,
  ) async {
    final rows = [
      _savedReport(id: 1, status: 'Open'),
      _savedReport(
        id: 2,
        status: 'In Progress',
        title: 'Image will not upload',
        createdAt: '2026-11-30T08:30:00Z',
      ),
      _savedReport(
        id: 3,
        status: 'Resolved',
        title: 'Batch record missing',
        createdAt: '2026-11-29T08:30:00Z',
      ),
      _savedReport(
        id: 4,
        title: 'Older report',
        createdAt: '2026-11-01T08:30:00Z',
      ),
    ];
    CacaoApi.client = fakeBackend(
      (request) async =>
          request.method == 'GET' && request.url.path == '/api/reports/issues'
          ? _reportsResponse(rows)
          : _jsonResponse({'detail': 'Not found'}, 404),
    );

    await _pumpReport(tester);

    // The portal shell owns the breadcrumb and page title now, so the body
    // starts with the tabbed content instead of repeating the header.
    expect(find.text('Home / Report an Issue'), findsNothing);
    expect(find.text('Report an Issue'), findsNothing);
    expect(find.text('Submit a Report'), findsOneWidget);
    expect(find.text('My Reports'), findsOneWidget);
    expect(find.text('Submit a New Report'), findsOneWidget);
    expect(
      find.text('Provide the details of the issue you encountered.'),
      findsOneWidget,
    );
    expect(
      find.text('e.g., Cannot upload classification image'),
      findsOneWidget,
    );
    expect(find.text('e.g., Farm, Web, Mobile App'), findsOneWidget);

    // The redundant "My Reports (Recent)" side panel is removed from the
    // Submit a Report tab...
    expect(find.text('My Reports (Recent)'), findsNothing);
    expect(find.text('Your recently submitted issue reports.'), findsNothing);
    expect(
      find.byKey(const ValueKey('issue-report-recent-card')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey('issue-report-form-card')),
      findsOneWidget,
    );
    // ...while the separate My Reports functionality stays available.
    expect(find.text('My Reports'), findsOneWidget);
    expect(find.text('Wrong grade for batch'), findsNothing);

    // Switching to My Reports still shows every saved report.
    await tester.tap(find.text('My Reports'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('issue-report-history-card')),
      findsOneWidget,
    );
    expect(find.text('Wrong grade for batch'), findsOneWidget);
    expect(find.text('Image will not upload'), findsOneWidget);
    expect(find.text('Batch record missing'), findsOneWidget);
    expect(find.text('Older report'), findsOneWidget);
    expect(find.text('Open'), findsWidgets);
    expect(find.text('In Progress'), findsOneWidget);
    expect(find.text('Resolved'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('mobile keeps the submit form and My Reports tab', (
    tester,
  ) async {
    CacaoApi.client = fakeBackend(
      (request) async =>
          request.method == 'GET' && request.url.path == '/api/reports/issues'
          ? _reportsResponse(const [])
          : _jsonResponse({'detail': 'Not found'}, 404),
    );

    await _pumpReport(tester, width: 360);

    expect(
      find.byKey(const ValueKey('issue-report-form-card')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('issue-report-recent-card')),
      findsNothing,
    );
    expect(tester.takeException(), isNull);

    expect(find.byKey(const ValueKey('issue-report-tabs')), findsOneWidget);
    await tester.tap(find.text('My Reports'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('issue-report-history-card')),
      findsOneWidget,
    );
    expect(find.text('No reports submitted yet.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('My Reports tab shows the full history and details', (
    tester,
  ) async {
    final rows = [
      _savedReport(id: 1, status: 'Open', title: 'Newest issue'),
      _savedReport(
        id: 2,
        status: 'Resolved',
        title: 'Second issue',
        createdAt: '2026-11-30T08:30:00Z',
      ),
      _savedReport(
        id: 3,
        status: 'In Progress',
        title: 'Third issue',
        createdAt: '2026-11-29T08:30:00Z',
      ),
      _savedReport(
        id: 4,
        title: 'Oldest issue',
        createdAt: '2026-11-01T08:30:00Z',
      ),
    ];
    CacaoApi.client = fakeBackend(
      (request) async =>
          request.method == 'GET' && request.url.path == '/api/reports/issues'
          ? _reportsResponse(rows)
          : _jsonResponse({'detail': 'Not found'}, 404),
    );

    await _pumpReport(tester);
    await tester.tap(find.text('My Reports'));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('issue-report-history-card')),
      findsOneWidget,
    );
    expect(find.text('Report History'), findsOneWidget);
    expect(find.text('Newest issue'), findsOneWidget);
    expect(find.text('Second issue'), findsOneWidget);
    expect(find.text('Third issue'), findsOneWidget);
    expect(find.text('Oldest issue'), findsOneWidget);
    expect(find.text('View Details'), findsNWidgets(4));

    await tester.tap(find.text('View Details').first);
    await tester.pumpAndSettle();
    expect(find.text('Report Details'), findsOneWidget);
    expect(find.text('LOCATION / BATCH'), findsOneWidget);
  });

  testWidgets('empty form is rejected locally before any request is sent', (
    tester,
  ) async {
    var postCalls = 0;
    CacaoApi.client = fakeBackend((request) async {
      if (request.method == 'POST') postCalls++;
      if (request.method == 'GET' &&
          request.url.path == '/api/reports/issues') {
        return _reportsResponse(const []);
      }
      return _jsonResponse({'detail': 'Not found'}, 404);
    });

    await _pumpReport(tester);
    await _tapSubmit(tester);
    await tester.pumpAndSettle();

    expect(find.text('Please enter a title.'), findsOneWidget);
    expect(find.text('Please choose a category.'), findsOneWidget);
    expect(postCalls, 0);
  });

  testWidgets(
    'submit persists through the API, blocks duplicate taps, and refreshes the recent list',
    (tester) async {
      final requests = <http.Request>[];
      final pending = Completer<http.Response>();
      final stored = <Map<String, dynamic>>[];

      CacaoApi.client = fakeBackend((request) async {
        requests.add(request);
        if (request.method == 'POST' &&
            request.url.path == '/api/reports/issues') {
          return pending.future;
        }
        if (request.method == 'GET' &&
            request.url.path == '/api/reports/issues') {
          return _reportsResponse(stored);
        }
        return _jsonResponse({'detail': 'Not found'}, 404);
      });

      await _pumpReport(tester);
      await _fillValidForm(tester);

      await _tapSubmit(tester);
      await tester.pump();
      expect(find.text('Submitting...'), findsOneWidget);

      // The button is disabled while loading; a second tap cannot enqueue a
      // second POST.
      await _tapSubmit(tester);
      await tester.pump();

      stored.add(_savedReport());
      pending.complete(
        _jsonResponse({
          'status': 'success',
          'data': _savedReport(),
          'duplicate': false,
        }),
      );
      await tester.pumpAndSettle();

      final posts = requests
          .where(
            (r) => r.method == 'POST' && r.url.path == '/api/reports/issues',
          )
          .toList();
      expect(posts, hasLength(1));
      expect(posts.single.headers['authorization'], 'Bearer farmer-test-token');
      final body = jsonDecode(posts.single.body) as Map<String, dynamic>;
      expect(body['title'], 'Wrong grade for batch');
      expect(body['category'], 'Wrong Grade Result');
      expect(body['description'], contains('saved cut test'));
      expect(body['client_request_id'], startsWith('rpt-'));

      expect(find.text('Report submitted!'), findsOneWidget);
      expect(
        requests.where((r) => r.method == 'GET').length,
        greaterThanOrEqualTo(2),
      );

      // The refreshed provider feeds the separate My Reports tab.
      await tester.tap(find.text('My Reports'));
      await tester.pumpAndSettle();
      expect(find.text('Wrong grade for batch'), findsWidgets);
      expect(find.text('Open'), findsWidgets);
    },
  );

  testWidgets(
    'backend failure keeps the answers and displays a retryable error',
    (tester) async {
      final posts = <http.Request>[];
      CacaoApi.client = fakeBackend((request) async {
        if (request.method == 'POST' &&
            request.url.path == '/api/reports/issues') {
          posts.add(request);
          return _jsonResponse({
            'detail': 'Could not save your report. Please try again.',
          }, 500);
        }
        if (request.method == 'GET' &&
            request.url.path == '/api/reports/issues') {
          return _reportsResponse(const []);
        }
        return _jsonResponse({'detail': 'Not found'}, 404);
      });

      await _pumpReport(tester);
      await _fillValidForm(tester);
      await _tapSubmit(tester);
      await tester.pumpAndSettle();

      expect(
        find.text('Could not save your report. Please try again.'),
        findsOneWidget,
      );
      expect(find.text('Retry'), findsOneWidget);
      expect(posts, hasLength(1));

      final titleField = find.byType(TextFormField).at(0);
      expect(
        tester.widget<TextFormField>(titleField).controller!.text,
        'Wrong grade for batch',
      );
    },
  );

  testWidgets('history surfaces provider errors and retry', (tester) async {
    var getCalls = 0;
    CacaoApi.client = fakeBackend((request) async {
      if (request.method == 'GET' &&
          request.url.path == '/api/reports/issues') {
        getCalls++;
        return _reportsResponse(const [], 500);
      }
      return _jsonResponse({'detail': 'Not found'}, 404);
    });

    await _pumpReport(tester);
    await tester.tap(find.text('My Reports'));
    await tester.pumpAndSettle();

    expect(find.text('Your reports could not be loaded.'), findsOneWidget);
    expect(find.text('Try Again'), findsOneWidget);

    final callsBeforeRetry = getCalls;
    await tester.tap(find.text('Try Again'));
    await tester.pumpAndSettle();
    expect(getCalls, greaterThan(callsBeforeRetry));
  });
}
