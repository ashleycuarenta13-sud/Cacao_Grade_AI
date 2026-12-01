import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:cacao/models/models.dart';
import 'package:cacao/providers/pending_uploads.dart';
import 'package:cacao/providers/state.dart';
import 'package:cacao/screens/farmer/farmer_dashboard.dart';
import 'package:cacao/services/api_service.dart';
import 'package:cacao/services/camera_capture.dart';
import 'package:cacao/services/farmer_batch_report.dart';
import 'package:cacao/widgets/dashboard_shell.dart';
import 'package:cacao/widgets/widgets.dart';
import 'package:dio/dio.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
// ignore: depend_on_referenced_packages
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_backend.dart';

const _farmer = AppUser(
  id: '1',
  name: 'Rico Respecia',
  email: 'rico@example.com',
  role: 'Farmer',
);

const _otherFarmer = AppUser(
  id: '2',
  name: 'Ashley Cuarenta',
  email: 'ashley@example.com',
  role: 'Farmer',
);

const _reportRows = [
  {
    'id': 42,
    'farmer_id': 1,
    'title': 'Wrong grade for batch',
    'category': 'Wrong Grade Result',
    'location': 'North Plot',
    'description': 'The saved cut test does not match the grade.',
    'status': 'Open',
    'created_at': '2026-12-01T08:30:00Z',
    'updated_at': '2026-12-01T08:30:00Z',
  },
  {
    'id': 43,
    'farmer_id': 1,
    'title': 'Image upload failed',
    'category': 'Image Upload Problem',
    'location': 'Mobile App',
    'description': 'The upload stops at ninety percent.',
    'status': 'In Progress',
    'created_at': '2026-11-29T08:30:00Z',
    'updated_at': '2026-11-29T08:30:00Z',
  },
];

const _batchRows = [
  {
    'id': 7,
    'user_id': 1,
    'farmer_id': 1,
    'name': 'North Plot Batch',
    'notes': 'Fermented for five days in a box.',
    'batch_notes': 'Fermented for five days in a box.',
    'quality_notes': 'Brown, evenly cut beans.',
    'status': 'Classified',
    'created_at': '2026-10-14T09:00:00',
    'farmer': 'Rico Respecia',
    'record_count': 2,
    'last_classification_at': '2026-10-14T09:05:00',
    'latest_stage': 'well_fermented',
    'latest_confidence': 0.84,
    'latest_filename': 'cut-test-001.jpg',
    'latest_quality_notes': 'Even brown cut surface.',
    'latest_recommendation': 'Suitable for premium chocolate production.',
  },
  {
    'id': 8,
    'user_id': 1,
    'farmer_id': 1,
    'name': 'South Plot Batch',
    'notes': 'Short fermentation.',
    'batch_notes': 'Short fermentation.',
    'quality_notes': 'Slightly pale beans.',
    'status': 'Classified',
    'created_at': '2026-10-13T09:00:00',
    'farmer': 'Rico Respecia',
    'record_count': 1,
    'last_classification_at': '2026-10-13T09:05:00',
    'latest_stage': 'over_fermented',
    'latest_confidence': 0.62,
    'latest_filename': 'cut-test-002.jpg',
  },
];

const _trends = {
  'status': 'success',
  'scope': 'own',
  'total_records': 3,
  'total_batches': 2,
  'average_confidence': 0.767,
  'stages': [
    {'stage': 'unfermented', 'count': 0, 'average_confidence': 0.0},
    {'stage': 'partially_fermented', 'count': 0, 'average_confidence': 0.0},
    {'stage': 'well_fermented', 'count': 2, 'average_confidence': 0.84},
    {'stage': 'over_fermented', 'count': 1, 'average_confidence': 0.62},
  ],
};

final _detail = {
  'status': 'success',
  'batch': {
    ..._batchRows.first,
    'records': [
      {
        'id': 31,
        'filename': 'cut-test-001.jpg',
        'predicted_class': 'well_fermented',
        'confidence': 0.84,
        'quality_notes': 'Even brown cut surface.',
        'recommendation': 'Suitable for premium chocolate production.',
        'created_at': '2026-10-14T09:05:00',
        'image_url': '/uploads/abc123.jpg',
        'engine': 'heuristic',
      },
    ],
  },
};

final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhf'
  'DwAChwGA60e6kgAAAABJRU5ErkJggg==',
);

class _FakeImagePicker extends ImagePickerPlatform {
  final sources = <ImageSource>[];

  @override
  Future<XFile?> getImageFromSource({
    required ImageSource source,
    ImagePickerOptions options = const ImagePickerOptions(),
  }) async {
    sources.add(source);
    return XFile.fromData(_png, path: 'cut-test.png', mimeType: 'image/png');
  }
}

Dio _fakeApi({
  List<int>? classifyCalls,
  bool emptyBatches = false,
  List<Map<String, dynamic>>? batchRows,
  int batchesStatus = 200,
  int trendsStatus = 200,
  bool connectionFailure = false,
  Map<int, Map<String, dynamic>>? detailById,
  Set<int> forbiddenDetailIds = const {},
  List<int>? detailCalls,
  List<Map<String, dynamic>>? reportRows,
  int reportsStatus = 200,
  bool reportsFailure = false,
  Future<http.Response> Function()? reportsGate,
}) {
  const headers = {'content-type': 'application/json'};

  return fakeBackend((request) async {
    final path = request.url.path;

    if (request.method == 'POST' && path == '/api/auth/logout') {
      return http.Response(
        jsonEncode({'status': 'success'}),
        200,
        headers: headers,
      );
    }

    if (request.method == 'GET' && path == '/api/batches') {
      if (batchesStatus != 200) {
        return http.Response(
          jsonEncode({'detail': 'Backend authentication failed.'}),
          batchesStatus,
          headers: headers,
        );
      }
      final rows = emptyBatches
          ? <Map<String, dynamic>>[]
          : batchRows ?? _batchRows;
      return http.Response(
        jsonEncode({
          'status': 'success',
          'count': rows.length,
          'scope': 'own',
          'data': rows,
        }),
        200,
        headers: headers,
      );
    }

    if (request.method == 'GET' && path == '/api/trends') {
      if (connectionFailure) throw StateError('simulated offline backend');
      if (trendsStatus != 200) {
        return http.Response(
          jsonEncode({
            'detail':
                'internal SQL trace: SELECT secret_column FROM private_table',
          }),
          trendsStatus,
          headers: headers,
        );
      }
      return http.Response(jsonEncode(_trends), 200, headers: headers);
    }

    if (request.method == 'GET' && path == '/api/reports/issues') {
      if (reportsGate != null) return reportsGate();
      if (reportsFailure) throw StateError('simulated offline backend');
      if (reportsStatus != 200) {
        return http.Response(
          jsonEncode({'detail': 'Reports could not be loaded.'}),
          reportsStatus,
          headers: headers,
        );
      }
      final rows = reportRows ?? const <Map<String, dynamic>>[];
      return http.Response(
        jsonEncode({'status': 'success', 'count': rows.length, 'data': rows}),
        200,
        headers: headers,
      );
    }

    final detailMatch = RegExp(r'^/api/batches/(\d+)$').firstMatch(path);
    if (request.method == 'GET' && detailMatch != null) {
      final detailId = int.tryParse(detailMatch.group(1)!);
      if (detailId != null) {
        detailCalls?.add(detailId);
        if (forbiddenDetailIds.contains(detailId)) {
          return http.Response(
            jsonEncode({'detail': 'Not allowed for this farmer.'}),
            403,
            headers: headers,
          );
        }
        final custom = detailById?[detailId];
        if (custom != null) {
          return http.Response(jsonEncode(custom), 200, headers: headers);
        }
      }
      return http.Response(jsonEncode(_detail), 200, headers: headers);
    }

    if (request.method == 'GET' && path.startsWith('/uploads/')) {
      return http.Response.bytes(
        _png,
        200,
        headers: {'content-type': 'image/png'},
      );
    }

    if (request.method == 'POST' && path == '/api/classify') {
      classifyCalls?.add(1);
      return http.Response(
        jsonEncode({
          'status': 'success',
          'id': 99,
          'predicted_class': 'well_fermented',
          'confidence': 0.88,
          'quality_notes': 'Even brown cut surface.',
          'recommendation': 'Suitable for premium chocolate production.',
          'image_url': '/uploads/abc123.jpg',
          'engine': 'heuristic',
        }),
        200,
        headers: headers,
      );
    }

    return http.Response(
      jsonEncode({'detail': 'Not found: $path'}),
      404,
      headers: headers,
    );
  });
}

Future<SharedPreferences> _seedPrefs({String token = 'farmer-token'}) async {
  SharedPreferences.setMockInitialValues({
    'cacao_auth_token': token,
    'ACC_auth_user': jsonEncode(_farmer.toJson()),
  });
  return SharedPreferences.getInstance();
}

Future<void> _pumpFarmer(
  WidgetTester tester, {
  required SharedPreferences prefs,
  required double width,
  Duration? Function(int retryCount, Object error)? retry,
}) async {
  tester.view.physicalSize = Size(width, 900);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [prefsProvider.overrideWithValue(prefs)],
      // Riverpod 3 retries failed providers with backoff by default. Tests
      // that assert a terminal error state invalidate that so pumpAndSettle
      // reaches the error branch instead of waiting out ten retries.
      retry: retry,
      child: MaterialApp(home: FarmerDashboard(user: _farmer)),
    ),
  );
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
}

Finder _historySearchField() => find.byWidgetPredicate(
  (widget) =>
      widget is TextField &&
      widget.decoration?.hintText == 'Search batch records...',
);

Finder _historyToolbarControl(String label) => find
    .ancestor(
      of: find.text(label),
      matching: find.byWidgetPredicate((widget) => widget is InputDecorator),
    )
    .first;

Future<void> _goToHistory(WidgetTester tester) async {
  await tester.tap(find.text('Batch History').first);
  await tester.pumpAndSettle();
}

/// The phone navigation bar only labels the selected destination, so the
/// responsive tests switch sections by icon at narrow widths.
Future<void> _tapFarmerNav(
  WidgetTester tester, {
  required String label,
  required IconData icon,
  required double width,
}) async {
  if (width >= 960) {
    await tester.tap(find.text(label).first);
  } else {
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.byIcon(icon),
      ),
    );
  }
  await tester.pumpAndSettle();
}

/// Keeps one mouse pointer alive for enter, exit, and re-enter assertions.
Future<TestGesture> _startMouseAt(WidgetTester tester, Offset position) async {
  final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
  await gesture.addPointer(location: position);
  await gesture.moveTo(position);
  await tester.pumpAndSettle();
  return gesture;
}

/// Uncompressed PDF text is emitted as one `(word)TJ` token per word.
String _pdfVisibleText(Uint8List bytes) {
  final raw = latin1.decode(bytes, allowInvalid: true);
  return RegExp(r'\((?:\\.|[^\\()])*\)')
      .allMatches(raw)
      .map((match) => match.group(0)!)
      .map((token) => token.substring(1, token.length - 1))
      .join(' ');
}

Future<void> _selectHistoryDropdown(
  WidgetTester tester,
  String label,
  String value,
) async {
  final field = find
      .ancestor(
        of: find.text(label),
        matching: find.byWidgetPredicate(
          (widget) => widget is DropdownButtonFormField<String>,
        ),
      )
      .first;
  await tester.tap(field);
  await tester.pumpAndSettle();
  await tester.tap(
    find.byWidgetPredicate(
      (widget) => widget is DropdownMenuItem<String> && widget.value == value,
    ),
  );
  await tester.pumpAndSettle();
}

List<Map<String, dynamic>> _paginationRows() => List.generate(8, (index) {
  final date = DateTime(2026, 10, 20).subtract(Duration(days: index));
  return {
    'id': 100 + index,
    'user_id': 1,
    'farmer_id': 1,
    'name': 'Pagination Batch ${index + 1}',
    'status': 'Classified',
    'created_at': date.toIso8601String(),
    'farmer': 'Rico Respecia',
    'record_count': 1,
    'last_classification_at': date.toIso8601String(),
    'latest_stage': 'well_fermented',
    'latest_confidence': 0.6 + index / 100,
    'latest_filename': 'pagination-$index.jpg',
  };
});

/// Detail payload for one batch id. The fake adapter wraps it the same way
/// `GET /api/batches/{id}` does; `fetchBatchDetail` unwraps `batch`.
Map<String, dynamic> _reportDetail(
  int id, {
  required String name,
  required String stage,
  String imageUrl = '/uploads/default.jpg',
  String? batchNotes,
  String? qualityNotes,
  String? recommendation,
  bool includeImage = true,
}) {
  final record = <String, dynamic>{
    'id': id * 10,
    'predicted_class': stage,
    'confidence': 0.8,
    'created_at': '2026-10-14T09:05:00',
    'validation': {'valid': true},
  };
  if (qualityNotes != null) record['quality_notes'] = qualityNotes;
  if (recommendation != null) record['recommendation'] = recommendation;
  if (includeImage) record['image_url'] = imageUrl;

  final batch = <String, dynamic>{
    'id': id,
    'name': name,
    'status': 'Classified',
    'records': [record],
  };
  if (batchNotes != null) batch['batch_notes'] = batchNotes;
  return {'status': 'success', 'batch': batch};
}

Future<void> _toggleBatchCheckbox(WidgetTester tester, String id) async {
  final checkbox = find.byKey(ValueKey<String>('history-select-$id'));
  await tester.ensureVisible(checkbox);
  await tester.pumpAndSettle();
  await tester.tap(checkbox);
  await tester.pumpAndSettle();
}

Finder _historyActionButton(String label) => find
    .ancestor(
      of: find.text(label),
      matching: find.byWidgetPredicate((widget) => widget is ButtonStyleButton),
    )
    .first;

Future<void> _tapHistoryAction(WidgetTester tester, String label) async {
  final button = _historyActionButton(label);
  await tester.ensureVisible(button);
  await tester.pumpAndSettle();
  await tester.tap(button);
}

/// Captures the single consolidated save and makes PDF text inspectable.
void _captureBulkSaves(
  List<({Uint8List bytes, String name})> saves, {
  List<String>? imageUrls,
}) {
  FarmerBatchReport.defaultCompress = false;
  FarmerBatchReport.imageLoaderOverride = (url) async {
    imageUrls?.add(url);
    return _png;
  };
  FarmerBatchReport.saverOverride = (bytes, name) async {
    saves.add((bytes: bytes, name: name));
  };
  addTearDown(() {
    FarmerBatchReport.defaultCompress = true;
    FarmerBatchReport.imageLoaderOverride = null;
    FarmerBatchReport.saverOverride = null;
  });
}

List<Map<String, dynamic>> _datedRows() {
  final now = DateTime.now();
  final fresh = now.subtract(const Duration(hours: 2)).toIso8601String();
  final old = now.subtract(const Duration(days: 40)).toIso8601String();
  return [
    {
      'id': 201,
      'user_id': 1,
      'farmer_id': 1,
      'name': 'Fresh Harvest Batch',
      'status': 'Classified',
      'created_at': fresh,
      'farmer': 'Rico Respecia',
      'record_count': 1,
      'last_classification_at': fresh,
      'latest_stage': 'well_fermented',
      'latest_confidence': 0.9,
      'latest_filename': 'fresh.jpg',
    },
    {
      'id': 202,
      'user_id': 1,
      'farmer_id': 1,
      'name': 'Old Harvest Batch',
      'status': 'Classified',
      'created_at': old,
      'farmer': 'Rico Respecia',
      'record_count': 1,
      'last_classification_at': old,
      'latest_stage': 'over_fermented',
      'latest_confidence': 0.7,
      'latest_filename': 'old.jpg',
    },
  ];
}

List<Map<String, dynamic>> _trendRows() {
  final now = DateTime.now();

  Map<String, dynamic> row({
    required int id,
    required String name,
    required int daysAgo,
    required String stage,
  }) {
    final date = now.subtract(Duration(days: daysAgo)).toIso8601String();
    return {
      'id': id,
      'user_id': 1,
      'farmer_id': 1,
      'name': name,
      'status': 'Classified',
      'created_at': date,
      'farmer': 'Rico Respecia',
      'record_count': 1,
      'last_classification_at': date,
      'latest_stage': stage,
      'latest_confidence': 0.8,
      'latest_filename': 'trend-$id.jpg',
    };
  }

  return [
    row(id: 301, name: 'Trend This Week', daysAgo: 1, stage: 'well_fermented'),
    row(
      id: 302,
      name: 'Trend This Month',
      daysAgo: 15,
      stage: 'over_fermented',
    ),
    row(
      id: 303,
      name: 'Trend Older',
      daysAgo: 45,
      stage: 'partially_fermented',
    ),
  ];
}

void main() {
  for (final width in <double>[1600, 1280, 1024, 834, 768, 430, 360]) {
    testWidgets('farmer workspace fits ${width.round()}px', (tester) async {
      CacaoApi.client = _fakeApi();
      final prefs = await _seedPrefs();
      await _pumpFarmer(tester, prefs: prefs, width: width);

      // Overview uses the authenticated farmer's real name and own records.
      expect(find.text('Good day, Rico Respecia'), findsOneWidget);
      expect(find.text('Total Batches'), findsWidgets);

      Size kpiSize(String label) => tester.getSize(
        find
            .ancestor(of: find.text(label), matching: find.byType(SurfaceCard))
            .first,
      );
      final totalCardSize = kpiSize('Total Batches');
      expect(kpiSize('Classified Batches'), totalCardSize);
      expect(kpiSize('Pending Batches'), totalCardSize);
      expect(kpiSize('Most Common Result'), totalCardSize);

      expect(find.text('Fermentation Distribution'), findsOneWidget);
      expect(find.text('Well-Fermented'), findsWidgets);
      expect(find.text('North Plot Batch'), findsOneWidget);

      await _tapFarmerNav(
        tester,
        label: 'Classify Beans',
        icon: Icons.photo_camera_outlined,
        width: width,
      );
      expect(find.text('Classify Beans'), findsWidgets);
      expect(find.text('Submit Cut-Test Image'), findsOneWidget);
      expect(find.text('Classification Summary'), findsOneWidget);
      if (width >= 960) {
        expect(find.text('Need assistance?'), findsNothing);
        expect(find.text('Back to Home'), findsNothing);
        expect(find.text('Log out'), findsOneWidget);
        expect(find.text('Account Settings'), findsOneWidget);
      }
      expect(
        find.widgetWithText(SectionHeading, 'Classify Beans'),
        findsNothing,
      );
      expect(find.text('Batch Name *'), findsOneWidget);
      expect(find.text('Upload Cut-Test Photo'), findsOneWidget);
      expect(find.text('Capture Photo'), findsOneWidget);
      expect(find.text('Choose Image'), findsOneWidget);
      expect(find.text('Batch Notes'), findsNothing);
      expect(find.text('Quality Notes'), findsNothing);
      expect(
        find.text(
          'Provide general information about this cacao batch and its '
          'fermentation process.',
        ),
        findsNothing,
      );
      expect(
        find.text(
          'Describe any observations about the physical condition and quality '
          'of your cacao beans.',
        ),
        findsNothing,
      );
      expect(
        find.text(
          'AI quality notes and recommendations are generated from the '
          'classification result.',
        ),
        findsNothing,
      );
      expect(find.text('Capture Photo'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await _tapFarmerNav(
        tester,
        label: 'Batch History',
        icon: Icons.inventory_2_outlined,
        width: width,
      );
      expect(find.text('Only the batches you submitted.'), findsOneWidget);
      expect(
        find.widgetWithText(SectionHeading, 'Batch History'),
        findsNothing,
      );
      expect(find.text('North Plot Batch'), findsOneWidget);
      expect(find.text('South Plot Batch'), findsOneWidget);

      await tester.ensureVisible(find.text('View Details').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('View Details').first);
      await tester.pumpAndSettle();
      expect(find.text('Batch Information'), findsOneWidget);
      expect(find.text('Classification Result'), findsWidgets);
      expect(find.text('Fermented for five days in a box.'), findsNothing);
      expect(find.text('Brown, evenly cut beans.'), findsNothing);
      expect(find.text('No batch notes added.'), findsNothing);
      expect(find.text('No quality observations added.'), findsNothing);
      expect(find.text('AI QUALITY ASSESSMENT'), findsOneWidget);
      expect(find.text('Even brown cut surface.'), findsOneWidget);
      expect(find.text('AI RECOMMENDATIONS'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('farmer portal keeps its shared cacao background images', (
    tester,
  ) async {
    CacaoApi.client = _fakeApi();
    final prefs = await _seedPrefs();
    await _pumpFarmer(tester, prefs: prefs, width: 1280);

    final heroBackground = find.byWidgetPredicate((widget) {
      if (widget is! Image) return false;
      final image = widget.image;
      return image is AssetImage &&
          image.assetName == 'assets/images/cacao-beans.png';
    });
    expect(heroBackground, findsOneWidget);

    final shellBackground = find.byWidgetPredicate((widget) {
      if (widget is! Container) return false;
      final decoration = widget.decoration;
      if (decoration is! BoxDecoration) return false;
      final image = decoration.image;
      return image is DecorationImage &&
          image.image is AssetImage &&
          (image.image as AssetImage).assetName ==
              'assets/images/cacao-landing-bg.png';
    });
    expect(shellBackground, findsOneWidget);

    // The same shell background must stay behind every Farmer destination.
    for (final tab in const [
      (label: 'Classify Beans', icon: Icons.photo_camera_outlined),
      (label: 'Batch History', icon: Icons.inventory_2_outlined),
      (label: 'Report an Issue', icon: Icons.report_problem_outlined),
      (label: 'Account Settings', icon: Icons.person_outline),
    ]) {
      await _tapFarmerNav(
        tester,
        label: tab.label,
        icon: tab.icon,
        width: 1280,
      );
      expect(shellBackground, findsOneWidget);
    }
  });

  testWidgets('dashboard shows a compact own-reports summary', (tester) async {
    CacaoApi.client = _fakeApi(reportRows: _reportRows);
    final prefs = await _seedPrefs();
    await _pumpFarmer(tester, prefs: prefs, width: 1280);

    expect(find.text('Issue Reports'), findsWidgets);
    expect(find.text('Your recently submitted reports.'), findsOneWidget);
    expect(find.text('Wrong grade for batch'), findsOneWidget);
    expect(find.text('Image upload failed'), findsOneWidget);
    expect(find.text('Open'), findsOneWidget);
    expect(find.text('In Progress'), findsOneWidget);
    expect(find.text('View All'), findsWidgets);
    expect(find.text('Report an Issue'), findsWidgets);

    final summaryCard = find
        .ancestor(
          of: find.text('Your recently submitted reports.'),
          matching: find.byType(SurfaceCard),
        )
        .first;
    final viewAll = find.descendant(
      of: summaryCard,
      matching: find.text('View All'),
    );
    await tester.ensureVisible(viewAll);
    await tester.pumpAndSettle();
    await tester.tap(viewAll);
    await tester.pumpAndSettle();
    expect(find.text('Workspace / Farmer Portal'), findsOneWidget);
    expect(find.text('Home / Report an Issue'), findsNothing);
    expect(
      tester.widget<DashboardShell>(find.byType(DashboardShell)).titles[3],
      'Report an Issue',
    );
    expect(find.text('Submit a Report'), findsOneWidget);
  });

  testWidgets('dashboard reports summary has an empty state', (tester) async {
    CacaoApi.client = _fakeApi();
    final prefs = await _seedPrefs();
    await _pumpFarmer(tester, prefs: prefs, width: 1280);
    expect(find.text('No reports submitted yet.'), findsOneWidget);
  });

  testWidgets('dashboard reports summary has an error state', (tester) async {
    CacaoApi.client = _fakeApi(reportsFailure: true);
    final prefs = await _seedPrefs();
    await _pumpFarmer(
      tester,
      prefs: prefs,
      width: 1280,
      // Surface the provider error immediately instead of retrying it.
      retry: (_, _) => null,
    );
    expect(find.text('Your reports could not be loaded.'), findsOneWidget);
    expect(find.text('Try Again'), findsOneWidget);
  });

  testWidgets(
    'dashboard reports summary shows a loading state while the provider waits',
    (tester) async {
      final pending = Completer<http.Response>();
      CacaoApi.client = _fakeApi(reportsGate: () => pending.future);
      final prefs = await _seedPrefs();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [prefsProvider.overrideWithValue(prefs)],
          child: MaterialApp(home: FarmerDashboard(user: _farmer)),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1));

      expect(find.text('Loading your reports…'), findsOneWidget);

      pending.complete(
        http.Response(
          jsonEncode({'status': 'success', 'count': 0, 'data': []}),
          200,
          headers: {'content-type': 'application/json'},
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('No reports submitted yet.'), findsOneWidget);
    },
  );

  testWidgets(
    'classify upload keeps empty capture and uses file picker for selected '
    'actions',
    (tester) async {
      CacaoApi.client = _fakeApi();
      final prefs = await _seedPrefs();

      final picker = _FakeImagePicker();
      final originalPicker = ImagePickerPlatform.instance;
      addTearDown(() => ImagePickerPlatform.instance = originalPicker);
      addTearDown(resetCameraCapture);
      final cameraCalls = <int>[];

      Future<void> tapAndSettle(Finder finder) async {
        await tester.runAsync(() async {
          await tester.tap(finder);
          await Future<void>.delayed(const Duration(milliseconds: 50));
        });
        await tester.pumpAndSettle();
      }

      await _pumpFarmer(tester, prefs: prefs, width: 1280);
      await tester.tap(find.text('Classify Beans').first);
      await tester.pumpAndSettle();

      ImagePickerPlatform.instance = picker;
      cameraCapture = (context) async {
        cameraCalls.add(1);
        return CapturedPhoto(bytes: _png, fileName: 'camera-photo.png');
      };

      const removedCopy =
          'AI quality notes and recommendations are generated from the '
          'classification result.';
      expect(find.text('Upload Cut-Test Photo'), findsOneWidget);
      expect(find.text('Capture Photo'), findsOneWidget);
      expect(find.text('Choose Image'), findsOneWidget);
      expect(find.text('Replace Image'), findsNothing);
      expect(find.text('Upload Another'), findsNothing);
      expect(find.widgetWithText(TextButton, 'Remove'), findsNothing);
      expect(find.text(removedCopy), findsNothing);
      expect(picker.sources, isEmpty);

      await tapAndSettle(find.text('Capture Photo'));
      expect(cameraCalls, hasLength(1));
      expect(picker.sources, isEmpty);
      expect(find.text('Replace Image'), findsNothing);
      expect(find.text('Upload Another'), findsOneWidget);
      expect(find.widgetWithText(TextButton, 'Remove'), findsOneWidget);
      expect(find.text('Capture Photo'), findsNothing);
      expect(find.text('Capture New'), findsNothing);
      expect(find.text(removedCopy), findsNothing);

      await tapAndSettle(find.widgetWithText(TextButton, 'Remove'));
      expect(find.text('Capture Photo'), findsOneWidget);
      expect(find.text('Choose Image'), findsOneWidget);
      expect(find.text('Upload Another'), findsNothing);

      await tapAndSettle(find.text('Choose Image'));
      expect(picker.sources.last, ImageSource.gallery);
      expect(find.text('Replace Image'), findsNothing);
      expect(find.text('Upload Another'), findsOneWidget);
      expect(find.widgetWithText(TextButton, 'Remove'), findsOneWidget);

      await tapAndSettle(find.text('Upload Another'));
      expect(picker.sources.last, ImageSource.gallery);
      expect(picker.sources, hasLength(2));

      await tapAndSettle(find.widgetWithText(TextButton, 'Remove'));
      expect(find.text('Capture Photo'), findsOneWidget);
      expect(find.text('Choose Image'), findsOneWidget);
      expect(find.text('Replace Image'), findsNothing);
      expect(find.text('Upload Another'), findsNothing);
      expect(find.widgetWithText(TextButton, 'Remove'), findsNothing);
      expect(find.text(removedCopy), findsNothing);
    },
  );

  testWidgets('camera failures keep the farmer in the upload UI', (
    tester,
  ) async {
    CacaoApi.client = _fakeApi();
    final prefs = await _seedPrefs();

    addTearDown(resetCameraCapture);

    await _pumpFarmer(tester, prefs: prefs, width: 1280);
    await tester.tap(find.text('Classify Beans').first);
    await tester.pumpAndSettle();

    cameraCapture = (context) async => throw const CameraUnavailableException(
      'Camera is unavailable or access was denied. Try Choose Image '
      'instead.',
    );

    expect(find.text('Capture Photo'), findsOneWidget);
    expect(find.text('Choose Image'), findsOneWidget);

    await tester.runAsync(() async {
      await tester.tap(find.text('Capture Photo'));
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pumpAndSettle();

    expect(
      find.text(
        'Camera is unavailable or access was denied. Try Choose Image '
        'instead.',
      ),
      findsOneWidget,
    );
    expect(find.text('Capture Photo'), findsOneWidget);
    expect(find.text('Choose Image'), findsOneWidget);
    expect(find.text('Upload Another'), findsNothing);
    expect(find.widgetWithText(TextButton, 'Remove'), findsNothing);
  });

  testWidgets('batch history removes repeated cards and keeps page order', (
    tester,
  ) async {
    CacaoApi.client = _fakeApi();
    final prefs = await _seedPrefs();
    await _pumpFarmer(tester, prefs: prefs, width: 1280);
    await _goToHistory(tester);

    expect(find.text('My Batch History'), findsNothing);
    expect(find.text('Total Batches'), findsNothing);
    expect(find.text('Classified Batches'), findsNothing);
    expect(find.text('Pending Batches'), findsNothing);
    expect(find.text('Most Common Result'), findsNothing);
    expect(find.text('2 of 2 classified batches'), findsNothing);

    expect(find.text('Only the batches you submitted.'), findsOneWidget);
    expect(_historySearchField(), findsOneWidget);
    expect(find.text('BATCH NAME'), findsOneWidget);
    expect(find.text('Showing 1 to 2 of 2 batches'), findsOneWidget);

    final subtitleY = tester
        .getTopLeft(find.text('Only the batches you submitted.'))
        .dy;
    final toolbarY = tester.getTopLeft(_historySearchField()).dy;
    final tableY = tester.getTopLeft(find.text('BATCH NAME')).dy;
    final paginationY = tester
        .getTopLeft(find.text('Showing 1 to 2 of 2 batches'))
        .dy;
    expect(subtitleY, lessThan(toolbarY));
    expect(toolbarY, lessThan(tableY));
    expect(tableY, lessThan(paginationY));
    expect(tester.takeException(), isNull);
  });

  testWidgets('history table columns and row heights stay aligned', (
    tester,
  ) async {
    CacaoApi.client = _fakeApi();
    final prefs = await _seedPrefs();
    await _pumpFarmer(tester, prefs: prefs, width: 1280);
    await _goToHistory(tester);

    for (final heading in [
      '#',
      'BATCH NAME',
      'PHOTO',
      'CLASSIFICATION RESULT',
      'CONFIDENCE',
      'DATE CLASSIFIED',
      'STATUS',
      'ACTION',
    ]) {
      expect(find.text(heading), findsOneWidget);
    }

    double leftEdge(String text) => tester.getTopLeft(find.text(text)).dx;
    double centerX(Finder finder) => tester.getRect(finder).center.dx;

    expect(leftEdge('BATCH NAME'), closeTo(leftEdge('North Plot Batch'), 1.0));
    expect(leftEdge('DATE CLASSIFIED'), closeTo(leftEdge('Oct 14, 2026'), 1.0));
    expect(
      centerX(find.text('CONFIDENCE')),
      closeTo(centerX(find.text('84.0%')), 1.0),
    );
    final actionButton = find
        .ancestor(
          of: find.text('View Details').first,
          matching: find.byType(TextButton),
        )
        .first;
    expect(centerX(find.text('ACTION')), closeTo(centerX(actionButton), 1.0));

    final firstRowY = tester.getTopLeft(find.text('North Plot Batch')).dy;
    final secondRowY = tester.getTopLeft(find.text('South Plot Batch')).dy;
    expect(secondRowY - firstRowY, closeTo(64.0, 1.0));
    expect(tester.takeException(), isNull);
  });

  testWidgets('history toolbar controls are equal and evenly spaced', (
    tester,
  ) async {
    CacaoApi.client = _fakeApi();
    final prefs = await _seedPrefs();
    await _pumpFarmer(tester, prefs: prefs, width: 1280);
    await _goToHistory(tester);

    const labels = [
      'Search Batch Records',
      'Status',
      'Classification Result',
      'Date Classified',
    ];
    final rects = [
      for (final label in labels) tester.getRect(_historyToolbarControl(label)),
    ];

    for (final rect in rects.skip(1)) {
      expect(rect.width, closeTo(rects.first.width, 0.5));
      expect(rect.height, closeTo(rects.first.height, 0.5));
      expect(rect.top, closeTo(rects.first.top, 0.5));
    }
    for (var i = 1; i < rects.length; i++) {
      expect(rects[i].left - rects[i - 1].right, closeTo(12.0, 0.5));
    }

    final card = tester.getRect(
      find
          .ancestor(
            of: _historySearchField(),
            matching: find.byType(SurfaceCard),
          )
          .first,
    );
    expect(
      rects.first.left - card.left,
      closeTo(card.right - rects.last.right, 1.0),
    );

    expect(find.text('All Results'), findsOneWidget);
    expect(find.text('All Dates'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('history toolbar uses balanced responsive rows', (tester) async {
    List<Rect> rects() => [
      for (final label in const [
        'Search Batch Records',
        'Status',
        'Classification Result',
        'Date Classified',
      ])
        tester.getRect(_historyToolbarControl(label)),
    ];

    CacaoApi.client = _fakeApi();
    final prefs = await _seedPrefs();

    await _pumpFarmer(tester, prefs: prefs, width: 1024);
    await _goToHistory(tester);
    var tablet = rects();
    expect(tablet[0].top, closeTo(tablet[1].top, 0.5));
    expect(tablet[2].top, closeTo(tablet[3].top, 0.5));
    expect(tablet[2].top, greaterThan(tablet[0].bottom));
    expect(tablet[0].width, closeTo(tablet[1].width, 0.5));
    expect(tablet[2].width, closeTo(tablet[3].width, 0.5));

    await _pumpFarmer(tester, prefs: prefs, width: 360);
    await _goToHistory(tester);
    final mobile = rects();
    for (var i = 1; i < mobile.length; i++) {
      expect(mobile[i].top, greaterThan(mobile[i - 1].bottom));
      expect(mobile[i].width, closeTo(mobile.first.width, 0.5));
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('history search filters by batch name and can be cleared', (
    tester,
  ) async {
    CacaoApi.client = _fakeApi();
    final prefs = await _seedPrefs();
    await _pumpFarmer(tester, prefs: prefs, width: 1280);
    await _goToHistory(tester);

    await tester.enterText(_historySearchField(), 'South');
    await tester.pumpAndSettle();
    expect(find.text('North Plot Batch'), findsNothing);
    expect(find.text('South Plot Batch'), findsOneWidget);

    await tester.tap(find.byTooltip('Clear search'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(_historySearchField()).controller!.text,
      '',
    );
    expect(find.text('North Plot Batch'), findsOneWidget);
    expect(find.text('South Plot Batch'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('fermentation filter uses the backend class name', (
    tester,
  ) async {
    CacaoApi.client = _fakeApi();
    final prefs = await _seedPrefs();
    await _pumpFarmer(tester, prefs: prefs, width: 1280);
    await _goToHistory(tester);

    await _selectHistoryDropdown(
      tester,
      'Classification Result',
      'over_fermented',
    );
    expect(find.text('North Plot Batch'), findsNothing);
    expect(find.text('South Plot Batch'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('classification date filter uses the recorded timestamp', (
    tester,
  ) async {
    CacaoApi.client = _fakeApi(batchRows: _datedRows());
    final prefs = await _seedPrefs();
    await _pumpFarmer(tester, prefs: prefs, width: 1280);
    await _goToHistory(tester);

    expect(find.text('Fresh Harvest Batch'), findsOneWidget);
    expect(find.text('Old Harvest Batch'), findsOneWidget);

    await _selectHistoryDropdown(tester, 'Date Classified', '7');
    expect(find.text('Fresh Harvest Batch'), findsOneWidget);
    expect(find.text('Old Harvest Batch'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('no search results can be cleared', (tester) async {
    CacaoApi.client = _fakeApi();
    final prefs = await _seedPrefs();
    await _pumpFarmer(tester, prefs: prefs, width: 1280);
    await _goToHistory(tester);

    await tester.enterText(_historySearchField(), 'No Such Batch');
    await tester.pumpAndSettle();
    expect(find.text('No matching batches found.'), findsOneWidget);

    await tester.tap(find.text('Clear Filters'));
    await tester.pumpAndSettle();
    expect(find.text('No matching batches found.'), findsNothing);
    expect(find.text('North Plot Batch'), findsOneWidget);
    expect(find.text('South Plot Batch'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('history pagination shows ranges and disabled edges', (
    tester,
  ) async {
    CacaoApi.client = _fakeApi(batchRows: _paginationRows());
    final prefs = await _seedPrefs();
    await _pumpFarmer(tester, prefs: prefs, width: 1280);
    await _goToHistory(tester);

    expect(find.text('Showing 1 to 5 of 8 batches'), findsOneWidget);
    Finder pageButton(String label) => find
        .ancestor(of: find.text(label), matching: find.byType(TextButton))
        .first;
    expect(tester.widget<TextButton>(pageButton('Previous')).onPressed, isNull);

    await tester.ensureVisible(find.text('Next'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text('Showing 6 to 8 of 8 batches'), findsOneWidget);
    expect(tester.widget<TextButton>(pageButton('Next')).onPressed, isNull);

    await tester.ensureVisible(find.text('Previous'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Previous'));
    await tester.pumpAndSettle();
    expect(find.text('Showing 1 to 5 of 8 batches'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('dashboard shows only three recent batches and View All works', (
    tester,
  ) async {
    CacaoApi.client = _fakeApi(batchRows: _paginationRows());
    final prefs = await _seedPrefs();
    await _pumpFarmer(tester, prefs: prefs, width: 1280);

    expect(find.text('Recent Classifications'), findsOneWidget);
    expect(find.text('Pagination Batch 1'), findsOneWidget);
    expect(find.text('Pagination Batch 2'), findsOneWidget);
    expect(find.text('Pagination Batch 3'), findsOneWidget);
    expect(find.text('Pagination Batch 4'), findsNothing);
    expect(find.text('Quick Actions'), findsNothing);

    final recentBatchesCard = find
        .ancestor(
          of: find.text('Recent Classifications'),
          matching: find.byType(SurfaceCard),
        )
        .first;
    final viewAll = find.descendant(
      of: recentBatchesCard,
      matching: find.text('View All'),
    );
    await tester.ensureVisible(viewAll);
    await tester.pumpAndSettle();
    await tester.tap(viewAll);
    await tester.pumpAndSettle();
    expect(find.text('Only the batches you submitted.'), findsOneWidget);
    expect(find.text('BATCH NAME'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('dashboard keeps insights separate from the distribution chart', (
    tester,
  ) async {
    CacaoApi.client = _fakeApi();
    final prefs = await _seedPrefs();
    await _pumpFarmer(tester, prefs: prefs, width: 1280);

    expect(find.text('Fermentation Distribution'), findsOneWidget);
    expect(find.text('2 · 66.7%'), findsOneWidget);
    expect(find.text('AI Quality Insights'), findsOneWidget);
    expect(find.text('Average confidence'), findsOneWidget);
    expect(find.text('76.7% across your classified records'), findsOneWidget);
    expect(find.text('AI quality observation'), findsOneWidget);
    expect(find.text('AI recommendation'), findsOneWidget);
    expect(find.text('Quick Actions'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('fermentation trends uses real history and date filters', (
    tester,
  ) async {
    CacaoApi.client = _fakeApi(batchRows: _trendRows());
    final prefs = await _seedPrefs();
    await _pumpFarmer(tester, prefs: prefs, width: 1280);

    expect(find.text('Classification Trends'), findsOneWidget);
    expect(find.text('1 classification in the last 7 days'), findsOneWidget);

    await tester.ensureVisible(find.text('30 Days'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('30 Days'));
    await tester.pumpAndSettle();
    expect(find.text('2 classifications in the last 30 days'), findsOneWidget);

    await tester.ensureVisible(find.text('All Time'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('All Time'));
    await tester.pumpAndSettle();
    expect(find.text('3 classifications across your history'), findsOneWidget);
    expect(find.text('Trend This Week'), findsOneWidget);
    expect(find.text('Trend This Month'), findsOneWidget);
    expect(find.text('Trend Older'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('fermentation trends handles insufficient data gracefully', (
    tester,
  ) async {
    final oldOnly = [_trendRows().last];
    CacaoApi.client = _fakeApi(batchRows: oldOnly);
    final prefs = await _seedPrefs();
    await _pumpFarmer(tester, prefs: prefs, width: 1280);

    expect(
      find.textContaining('No completed classifications in the last 7 days.'),
      findsOneWidget,
    );

    await tester.ensureVisible(find.text('All Time'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('All Time'));
    await tester.pumpAndSettle();
    expect(find.text('1 classification across your history'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('empty personal records show the exact empty state and action', (
    tester,
  ) async {
    CacaoApi.client = _fakeApi(emptyBatches: true);
    final prefs = await _seedPrefs();
    await _pumpFarmer(tester, prefs: prefs, width: 1280);

    expect(
      find.text("You haven't submitted any cacao batches yet."),
      findsOneWidget,
    );
    final actions = find.text('Classify New Image');
    expect(actions, findsNWidgets(2));
    await tester.tap(actions.last);
    await tester.pumpAndSettle();
    expect(
      find.text('Upload a cut-test photo to receive an immediate result.'),
      findsOneWidget,
    );
  });

  testWidgets('connection failure is distinct and Try Again retries', (
    tester,
  ) async {
    CacaoApi.client = _fakeApi(connectionFailure: true);
    final prefs = await _seedPrefs();
    await _pumpFarmer(tester, prefs: prefs, width: 1280);

    expect(find.text('Cannot reach the backend server.'), findsOneWidget);
    expect(find.text('Try Again'), findsOneWidget);
    expect(
      find.text("You haven't submitted any cacao batches yet."),
      findsNothing,
    );
    // Batches loaded successfully: only the trends card is in failure state.
    expect(find.text('Total Batches'), findsOneWidget);
    expect(find.text('North Plot Batch'), findsOneWidget);

    CacaoApi.client = _fakeApi();
    await tester.ensureVisible(find.text('Try Again'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Try Again'));
    await tester.pumpAndSettle();

    expect(find.text('Cannot reach the backend server.'), findsNothing);
    expect(find.text('Fermentation Distribution'), findsOneWidget);
  });

  testWidgets('a batch failure does not hide successful trends', (
    tester,
  ) async {
    CacaoApi.client = _fakeApi(batchesStatus: 500);
    final prefs = await _seedPrefs();
    await _pumpFarmer(tester, prefs: prefs, width: 1280);

    expect(find.text('Could not load your batches.'), findsOneWidget);
    expect(find.text('Total Batches'), findsNothing);
    expect(find.text('Fermentation Distribution'), findsOneWidget);
  });

  testWidgets('a trends failure does not hide successful batches', (
    tester,
  ) async {
    CacaoApi.client = _fakeApi(trendsStatus: 500);
    final prefs = await _seedPrefs();
    await _pumpFarmer(tester, prefs: prefs, width: 1280);

    expect(
      find.text('Could not load your fermentation results.'),
      findsOneWidget,
    );
    expect(find.text('Fermentation Distribution'), findsNothing);
    expect(find.text('Total Batches'), findsOneWidget);
    expect(find.text('North Plot Batch'), findsOneWidget);
  });

  testWidgets('authentication failure starts the existing sign-out flow', (
    tester,
  ) async {
    CacaoApi.client = _fakeApi(batchesStatus: 401);
    final prefs = await _seedPrefs();
    await _pumpFarmer(tester, prefs: prefs, width: 1280);

    expect(find.text('Your session has expired.'), findsOneWidget);
    expect(find.text('Sign In Again'), findsOneWidget);

    final container = ProviderScope.containerOf(
      tester.element(find.byType(FarmerDashboard)),
    );
    expect(container.read(authProvider), isNotNull);
    await tester.tap(find.text('Sign In Again'));
    await tester.pumpAndSettle();
    expect(container.read(authProvider), isNull);
  });

  testWidgets('server errors stay friendly and hide backend details', (
    tester,
  ) async {
    CacaoApi.client = _fakeApi(trendsStatus: 500);
    final prefs = await _seedPrefs();
    await _pumpFarmer(tester, prefs: prefs, width: 1280);

    expect(
      find.text('Could not load your fermentation results.'),
      findsOneWidget,
    );
    expect(find.text('Try Again'), findsOneWidget);
    expect(find.textContaining('internal SQL trace'), findsNothing);
  });

  test('a queued photo cannot be replayed under another farmer', () async {
    final classifyCalls = <int>[];
    CacaoApi.client = _fakeApi(classifyCalls: classifyCalls);

    final prefs = await _seedPrefs(token: 'token-a');
    final container = ProviderContainer(
      overrides: [prefsProvider.overrideWithValue(prefs)],
    );
    addTearDown(container.dispose);

    final notifier = container.read(pendingUploadsProvider.notifier);
    await notifier.enqueue(
      imageBytes: Uint8List.fromList(_png),
      fileName: 'cut-test.png',
      batchName: 'Queued By Rico',
    );

    // Another farmer signs in on the same device. The backend would save this
    // photo under Ashley, so the client must not replay it.
    await prefs.setString('cacao_auth_token', 'token-b');
    await container.read(authProvider.notifier).signIn(_otherFarmer);
    expect(await notifier.flush(), 0);
    expect(classifyCalls, isEmpty);
    expect(container.read(pendingUploadsProvider), hasLength(1));

    // Rico signing back in makes the same queued photo retryable again.
    await prefs.setString('cacao_auth_token', 'token-a');
    await container.read(authProvider.notifier).signIn(_farmer);
    expect(await notifier.flush(), 1);
    expect(classifyCalls, hasLength(1));
    expect(container.read(pendingUploadsProvider), isEmpty);
  });

  test('switching farmers drops the previous dashboard cache', () async {
    const headers = {'content-type': 'application/json'};
    var batchRequests = 0;

    CacaoApi.client = fakeBackend((request) async {
      final token = request.headers['authorization'];
      final isSecondFarmer = token == 'Bearer token-b';

      if (request.method == 'GET' && request.url.path == '/api/batches') {
        batchRequests++;
        final rows = isSecondFarmer ? <Map<String, dynamic>>[] : _batchRows;
        return http.Response(
          jsonEncode({
            'status': 'success',
            'count': rows.length,
            'scope': 'own',
            'data': rows,
          }),
          200,
          headers: headers,
        );
      }

      if (request.method == 'GET' && request.url.path == '/api/trends') {
        return http.Response(
          jsonEncode({
            'status': 'success',
            'scope': 'own',
            'total_records': isSecondFarmer ? 0 : 3,
            'total_batches': isSecondFarmer ? 0 : 2,
            'average_confidence': isSecondFarmer ? 0.0 : 0.767,
            'stages': const <Map<String, dynamic>>[],
          }),
          200,
          headers: headers,
        );
      }

      if (request.method == 'GET' &&
          request.url.path == '/api/reports/issues') {
        return http.Response(
          jsonEncode({
            'status': 'success',
            'count': 0,
            'data': const <Map<String, dynamic>>[],
          }),
          200,
          headers: headers,
        );
      }

      return http.Response(
        jsonEncode({'detail': 'Not found: ${request.url.path}'}),
        404,
        headers: headers,
      );
    });

    final prefs = await _seedPrefs(token: 'token-a');
    final container = ProviderContainer(
      overrides: [prefsProvider.overrideWithValue(prefs)],
    );
    addTearDown(container.dispose);

    expect(await container.read(serverBatchesProvider.future), isNotEmpty);
    expect(await container.read(trendsProvider.future), isNotEmpty);
    expect(batchRequests, 1);

    // The same running app signs in as another Farmer. Cached server responses
    // belong to the previous account and must not be shown to this one.
    await prefs.setString('cacao_auth_token', 'token-b');
    await container.read(authProvider.notifier).signIn(_otherFarmer);

    expect(await container.read(serverBatchesProvider.future), isEmpty);
    expect(
      await container.read(trendsProvider.future),
      containsPair('total_batches', 0),
    );
    expect(await container.read(myIssueReportsProvider.future), isEmpty);
    expect(batchRequests, 2);
  });

  testWidgets(
    'fermentation distribution segments show counts on tap and hover',
    (tester) async {
      CacaoApi.client = _fakeApi();
      final prefs = await _seedPrefs();
      await _pumpFarmer(tester, prefs: prefs, width: 1280);

      final chart = find.byKey(const Key('fermentation-distribution-chart'));
      await tester.ensureVisible(chart);
      await tester.pumpAndSettle();
      final rect = tester.getRect(chart);

      // The painter starts at 12 o'clock and the first segment owns 2/3 of the
      // circle, so 45 degrees clockwise is safely inside "Well-Fermented".
      final point = rect.center + const Offset(58, -58);

      await tester.tapAt(point);
      await tester.pumpAndSettle();
      final mouse = await _startMouseAt(tester, point);
      expect(find.text('Well-Fermented'), findsWidgets);
      expect(find.text('2 batches'), findsOneWidget);
      expect(find.text('66.7% of classified batches'), findsOneWidget);

      await mouse.moveTo(rect.center + Offset(rect.width, 0));
      await tester.pumpAndSettle();
      expect(find.text('2 batches'), findsNothing);

      await mouse.moveTo(point);
      await tester.pumpAndSettle();
      expect(find.text('Well-Fermented'), findsWidgets);
      expect(find.text('2 batches'), findsOneWidget);
      expect(find.text('66.7% of classified batches'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'trend segments show period category and count on tap and hover',
    (tester) async {
      CacaoApi.client = _fakeApi(batchRows: _trendRows());
      final prefs = await _seedPrefs();
      await _pumpFarmer(tester, prefs: prefs, width: 1280);

      await tester.ensureVisible(find.text('All Time'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('All Time'));
      await tester.pumpAndSettle();

      Finder segmentFor(String stageKey) => find.byWidgetPredicate((widget) {
        final key = widget.key;
        return key is ValueKey<String> &&
            key.value.startsWith('trend-segment-') &&
            key.value.endsWith('-$stageKey');
      });

      final wellSegment = segmentFor('well_fermented');
      expect(wellSegment, findsOneWidget);
      await tester.ensureVisible(wellSegment);
      await tester.pumpAndSettle();

      final keyValue =
          (tester.widget(wellSegment).key! as ValueKey<String>).value;
      final period = keyValue.substring(
        'trend-segment-'.length,
        keyValue.length - '-well_fermented'.length,
      );

      await tester.tap(wellSegment);
      await tester.pumpAndSettle();
      final segmentCenter = tester.getCenter(wellSegment);
      final mouse = await _startMouseAt(tester, segmentCenter);
      expect(find.text(period), findsOneWidget);
      expect(find.text('Well-Fermented'), findsWidgets);
      expect(find.text('1 classification'), findsOneWidget);
      expect(find.textContaining(' in this period'), findsOneWidget);

      await mouse.moveTo(tester.getCenter(find.text('Classification Trends')));
      await tester.pumpAndSettle();
      expect(find.text('1 classification'), findsNothing);

      await mouse.moveTo(segmentCenter);
      await tester.pumpAndSettle();
      expect(find.text(period), findsOneWidget);
      expect(find.text('Well-Fermented'), findsWidgets);
      expect(find.text('1 classification'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Batch Details downloads the selected batch report', (
    tester,
  ) async {
    final saves = <({Uint8List bytes, String name})>[];
    String? requestedImage;
    FarmerBatchReport.imageLoaderOverride = (url) async {
      requestedImage = url;
      return _png;
    };
    FarmerBatchReport.saverOverride = (bytes, name) async {
      saves.add((bytes: bytes, name: name));
    };
    addTearDown(() {
      FarmerBatchReport.imageLoaderOverride = null;
      FarmerBatchReport.saverOverride = null;
    });

    CacaoApi.client = _fakeApi();
    final prefs = await _seedPrefs();
    await _pumpFarmer(tester, prefs: prefs, width: 1280);
    await _goToHistory(tester);

    await tester.ensureVisible(find.text('View Details').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('View Details').first);
    await tester.pumpAndSettle();

    expect(find.text('Download Report'), findsOneWidget);
    expect(find.text('AI QUALITY ASSESSMENT'), findsOneWidget);
    expect(find.text('IMAGE QUALITY VALIDATION'), findsOneWidget);

    await tester.tap(find.text('Download Report'));
    await tester.pumpAndSettle();

    expect(requestedImage, '/uploads/abc123.jpg');
    expect(saves, hasLength(1));
    expect(saves.single.name, 'CacaoGradeAI_Batch_Report_7.pdf');
    expect(String.fromCharCodes(saves.single.bytes.take(5)), '%PDF-');
    expect(find.text('Report downloaded successfully.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test(
    'batch report PDF flows long saved AI text across numbered pages',
    () async {
      // One wrapped paragraph per saved field, not one PDF line per sentence.
      final notes = List.generate(
        180,
        (index) => 'Saved observation ${index + 1}.',
      ).join(' ');
      final recommendation = List.generate(
        120,
        (index) => 'Saved recommendation ${index + 1}.',
      ).join(' ');
      final batchRow = Map<String, dynamic>.from(_batchRows.first)
        ..['latest_quality_notes'] = notes
        ..['latest_recommendation'] = recommendation;
      final record = {
        'predicted_class': 'well_fermented',
        'confidence': 0.84,
        'quality_notes': notes,
        'recommendation': recommendation,
        'created_at': '2026-10-14T09:05:00',
        'image_url': '/uploads/abc123.jpg',
        'validation': {'valid': true},
      };

      final bytes = await FarmerBatchReport.buildPdf(
        FarmerBatchReportData(
          batch: Batch.fromApi(batchRow),
          detail: {
            ...batchRow,
            'records': [record],
          },
          farmer: _farmer,
          imageUrl: '/uploads/abc123.jpg',
        ),
        imageBytes: _png,
        compress: false,
      );
      final raw = latin1.decode(bytes, allowInvalid: true);
      final text = _pdfVisibleText(bytes);

      expect(raw, contains('%PDF-'));
      expect(raw, contains('%%EOF'));
      expect(RegExp(r'/Subtype\s*/Image').hasMatch(raw), isTrue);
      expect(text, contains('Well-Fermented'));
      expect(text, contains('Valid cut-test image'));
      expect(text, contains('Saved observation 1.'));
      expect(text, contains('Saved recommendation 1.'));
      expect(text, contains('Page 1 of'));
      expect(RegExp(r'/Type\s*/Page\b').allMatches(raw).length, greaterThan(1));
    },
  );

  test('batch report PDF handles missing photo and optional fields', () async {
    final bytes = await FarmerBatchReport.buildPdf(
      FarmerBatchReportData(
        batch: Batch(
          id: '99',
          name: 'Sparse Batch',
          createdAt: DateTime(2026, 11, 22),
        ),
        detail: null,
      ),
      compress: false,
    );
    final raw = latin1.decode(bytes, allowInvalid: true);
    final text = _pdfVisibleText(bytes);

    expect(raw, contains('%PDF-'));
    expect(raw, contains('%%EOF'));
    expect(text, contains('Cut-test photo unavailable'));
    expect(text, contains('Image Quality Validation'));
    expect(text, contains('Not available'));
    expect(RegExp(r'/Subtype\s*/Image').hasMatch(raw), isFalse);
  });

  testWidgets('history selection survives pagination and filtering', (
    tester,
  ) async {
    CacaoApi.client = _fakeApi(batchRows: _paginationRows());
    final prefs = await _seedPrefs();
    await _pumpFarmer(tester, prefs: prefs, width: 1280);
    await _goToHistory(tester);

    await _toggleBatchCheckbox(tester, '100');
    expect(find.text('1 selected'), findsOneWidget);

    await tester.ensureVisible(find.text('Next'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text('Pagination Batch 1'), findsNothing);
    expect(find.text('1 selected'), findsOneWidget);

    await _toggleBatchCheckbox(tester, '105');
    expect(find.text('2 selected'), findsOneWidget);

    await tester.ensureVisible(find.text('Previous'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Previous'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<Checkbox>(
            find.byKey(const ValueKey<String>('history-select-100')),
          )
          .value,
      isTrue,
    );
    expect(find.text('2 selected'), findsOneWidget);

    await tester.enterText(_historySearchField(), 'Pagination Batch 1');
    await tester.pumpAndSettle();
    expect(find.text('2 selected'), findsOneWidget);
    expect(find.text('Pagination Batch 2'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('header checkbox is tri-state over filtered records', (
    tester,
  ) async {
    CacaoApi.client = _fakeApi();
    final prefs = await _seedPrefs();
    await _pumpFarmer(tester, prefs: prefs, width: 1280);
    await _goToHistory(tester);

    final header = find.byKey(const Key('history-select-all-checkbox'));
    await tester.ensureVisible(header);
    await tester.pumpAndSettle();
    expect(tester.widget<Checkbox>(header).value, isFalse);

    expect(find.text('Select All (Filtered)'), findsOneWidget);
    expect(find.text('Clear Selection'), findsOneWidget);

    await tester.enterText(_historySearchField(), 'South');
    await tester.pumpAndSettle();
    await _tapHistoryAction(tester, 'Select All (Filtered)');
    await tester.pumpAndSettle();
    expect(find.text('1 selected'), findsOneWidget);
    expect(
      tester
          .widget<Checkbox>(
            find.byKey(const ValueKey<String>('history-select-8')),
          )
          .value,
      isTrue,
    );

    await tester.tap(find.byTooltip('Clear search'));
    await tester.pumpAndSettle();
    expect(find.text('1 selected'), findsOneWidget);
    expect(tester.widget<Checkbox>(header).value, isNull);

    await _tapHistoryAction(tester, 'Clear Selection');
    await tester.pumpAndSettle();
    expect(find.text('0 selected'), findsOneWidget);
    expect(
      tester
          .widget<Checkbox>(
            find.byKey(const ValueKey<String>('history-select-7')),
          )
          .value,
      isFalse,
    );

    // The header checkbox itself also selects every currently filtered row.
    await tester.tap(header);
    await tester.pumpAndSettle();
    expect(find.text('2 selected'), findsOneWidget);
    await tester.tap(header);
    await tester.pumpAndSettle();
    expect(find.text('0 selected'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('selected bulk export saves one PDF with both batches', (
    tester,
  ) async {
    final saves = <({Uint8List bytes, String name})>[];
    final imageUrls = <String>[];
    _captureBulkSaves(saves, imageUrls: imageUrls);
    // The list endpoint has no batch notes here, so the report must use the
    // `batch_notes` stored in each detail payload.
    final rowsWithoutNotes = _batchRows
        .map(
          (row) => Map<String, dynamic>.from(row)
            ..remove('notes')
            ..remove('batch_notes'),
        )
        .toList();
    CacaoApi.client = _fakeApi(
      batchRows: rowsWithoutNotes,
      detailById: {
        7: _reportDetail(
          7,
          name: 'North Plot Batch',
          stage: 'well_fermented',
          imageUrl: '/uploads/north.jpg',
          batchNotes: 'North batch note.',
          qualityNotes: 'North saved observation.',
        ),
        8: _reportDetail(
          8,
          name: 'South Plot Batch',
          stage: 'over_fermented',
          imageUrl: '/uploads/south.jpg',
          batchNotes: 'South batch note.',
          qualityNotes: 'South saved observation.',
        ),
      },
    );
    final prefs = await _seedPrefs();
    await _pumpFarmer(tester, prefs: prefs, width: 1280);
    await _goToHistory(tester);

    await _toggleBatchCheckbox(tester, '7');
    await _toggleBatchCheckbox(tester, '8');
    expect(find.text('2 selected'), findsOneWidget);

    final download = _historyActionButton('Download Selected Reports');
    await tester.ensureVisible(download);
    await tester.pumpAndSettle();
    await tester.tap(download);
    // A second tap while the export is busy must not start another save.
    await tester.tap(download);
    await tester.pumpAndSettle();

    expect(saves, hasLength(1));
    expect(
      saves.single.name,
      matches(
        RegExp(r'^CacaoGradeAI_Selected_Batch_Reports_\d{4}-\d{2}-\d{2}\.pdf$'),
      ),
    );
    final raw = latin1.decode(saves.single.bytes, allowInvalid: true);
    final text = _pdfVisibleText(saves.single.bytes);
    expect(raw, contains('%PDF-'));
    expect(raw, contains('%%EOF'));
    expect(text, contains('Farmer Batch Classification Report'));
    expect(text, contains('North Plot Batch'));
    expect(text, contains('South Plot Batch'));
    expect(text, contains('North batch note.'));
    expect(text, contains('South batch note.'));
    expect(
      imageUrls,
      containsAll(['/uploads/north.jpg', '/uploads/south.jpg']),
    );
    expect(find.textContaining('2 reports downloaded.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('all-reports export includes records beyond page one', (
    tester,
  ) async {
    final saves = <({Uint8List bytes, String name})>[];
    _captureBulkSaves(saves);
    final detailCalls = <int>[];
    CacaoApi.client = _fakeApi(
      batchRows: _paginationRows(),
      detailCalls: detailCalls,
    );
    final prefs = await _seedPrefs();
    await _pumpFarmer(tester, prefs: prefs, width: 1280);
    await _goToHistory(tester);
    expect(find.text('Showing 1 to 5 of 8 batches'), findsOneWidget);

    await _tapHistoryAction(tester, 'Download All Reports');
    await tester.pumpAndSettle();

    expect(saves, hasLength(1));
    expect(
      saves.single.name,
      matches(
        RegExp(r'^CacaoGradeAI_All_Batch_Reports_\d{4}-\d{2}-\d{2}\.pdf$'),
      ),
    );
    expect(detailCalls, containsAll([100, 105, 107]));
    final text = _pdfVisibleText(saves.single.bytes);
    expect(text, contains('Pagination Batch 1'));
    expect(text, contains('Pagination Batch 8'));
    expect(find.textContaining('8 reports downloaded.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('consolidated PDF tolerates missing photos, notes and farmer', () async {
    final bytes = await FarmerBatchReport.buildConsolidatedPdf(
      [
        FarmerBatchReportData(
          batch: Batch(
            id: '91',
            name: 'Sparse Batch',
            createdAt: DateTime(2026, 10, 1),
          ),
          detail: null,
        ),
        FarmerBatchReportData(
          batch: Batch(
            id: '92',
            name: 'Noted Batch',
            createdAt: DateTime(2026, 10, 2),
          ),
          detail: {
            'batch_notes': 'Fallback batch note.',
            'records': [
              {
                'predicted_class': 'well_fermented',
                'confidence': 0.75,
                'created_at': '2026-10-02T09:00:00',
                'image_url': '/uploads/noted.jpg',
              },
            ],
          },
          imageUrl: '/uploads/noted.jpg',
        ),
      ],
      imageBytesByUrl: {'/uploads/noted.jpg': _png},
      compress: false,
    );

    final raw = latin1.decode(bytes, allowInvalid: true);
    final text = _pdfVisibleText(bytes);
    expect(raw, contains('%PDF-'));
    expect(raw, contains('%%EOF'));
    expect(text, contains('Farmer Batch Classification Report'));
    expect(text, contains('Sparse Batch'));
    expect(text, contains('Noted Batch'));
    expect(text, contains('No saved batch notes.'));
    expect(text, contains('Fallback batch note.'));
    expect(text, contains('No saved AI quality notes.'));
    expect(text, contains('No saved AI recommendation.'));
    expect(text, contains('Cut-test photo unavailable'));
    expect(text, contains('Not available'));
    // A PNG with an alpha channel also emits its soft mask as an image.
    expect(RegExp(r'/Subtype\s*/Image').hasMatch(raw), isTrue);
  });

  testWidgets('ownership failures are skipped without an empty save', (
    tester,
  ) async {
    final saves = <({Uint8List bytes, String name})>[];
    _captureBulkSaves(saves);
    CacaoApi.client = _fakeApi(forbiddenDetailIds: {8});
    final prefs = await _seedPrefs();
    await _pumpFarmer(tester, prefs: prefs, width: 1280);
    await _goToHistory(tester);

    await _toggleBatchCheckbox(tester, '7');
    await _toggleBatchCheckbox(tester, '8');
    await _tapHistoryAction(tester, 'Download Selected Reports');
    await tester.pumpAndSettle();

    expect(saves, hasLength(1));
    final text = _pdfVisibleText(saves.single.bytes);
    expect(text, contains('North Plot Batch'));
    expect(text, isNot(contains('South Plot Batch')));
    expect(find.textContaining('1 batch could not be loaded.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
