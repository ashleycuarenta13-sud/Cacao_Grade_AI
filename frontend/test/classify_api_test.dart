import 'dart:convert';
import 'dart:typed_data';

import 'package:cacao/services/api_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_backend.dart';

/// Covers the Flutter side of Activity 2, Part D: the client sends the photo
/// with the session token and renders whatever business logic the backend
/// answered with.
void main() {
  const payload = {
    'status': 'success',
    'id': 42,
    'predicted_class': 'well_fermented',
    'confidence': 0.87,
    'quality_notes': 'Cut surface is an even rich brown.',
    'recommendation': 'Well-fermented cacao bean.',
    'image_url': '/uploads/abc123.jpg',
    'engine': 'heuristic',
  };

  setUp(() {
    SharedPreferences.setMockInitialValues({'cacao_auth_token': 'test-token'});
  });

  test('classify posts the photo as multipart with the bearer token', () async {
    http.Request? seen;

    CacaoApi.client = fakeBackend((request) async {
      seen = request;
      return http.Response(
        jsonEncode(payload),
        200,
        headers: {'content-type': 'application/json'},
      );
    });

    final result = await CacaoApi.classify(
      bytes: Uint8List.fromList([1, 2, 3, 4]),
      fileName: 'cut-test.png',
      batchName: 'North Plot 001',
    );

    // The payload the result screen renders.
    expect(result['predicted_class'], 'well_fermented');
    expect(result['confidence'], 0.87);
    expect(result['quality_notes'], isNotEmpty);
    expect(result['recommendation'], isNotEmpty);
    expect(result['image_url'], '/uploads/abc123.jpg');

    expect(seen, isNotNull);
    expect(seen!.method, 'POST');
    expect(seen!.url.path, '/api/classify');
    expect(seen!.headers['authorization'], 'Bearer test-token');
    expect(seen!.headers['content-type'], contains('multipart/form-data'));

    final body = utf8.decode(seen!.bodyBytes);
    // dio and package:http differ only in how they capitalise a part header,
    // so the check is on the value rather than on the spelling.
    final wire = body.toLowerCase();
    expect(wire, contains('content-type: image/png'));
    expect(body, contains('filename="cut-test.png"'));
    expect(body, contains('North Plot 001'));
    expect(body, contains('cut-test.png'));
    expect(body, isNot(contains('name="notes"')));
    expect(body, isNot(contains('name="quality_notes"')));
  });

  test('analyze posts the photo and batch name without manual notes', () async {
    http.Request? seen;

    CacaoApi.client = fakeBackend((request) async {
      seen = request;
      return http.Response(
        jsonEncode({
          'status': 'success',
          'draft_id': 'draft-123',
          'quality_notes': 'AI observation',
        }),
        200,
        headers: {'content-type': 'application/json'},
      );
    });

    final result = await CacaoApi.analyze(
      bytes: Uint8List.fromList([1, 2, 3, 4]),
      fileName: 'cut-test.jpg',
      batchName: 'North Plot 002',
    );

    expect(result['draft_id'], 'draft-123');
    expect(seen, isNotNull);
    expect(seen!.url.path, '/api/analyze');

    final body = utf8.decode(seen!.bodyBytes);
    expect(body, contains('North Plot 002'));
    expect(body, contains('name="batch_name"'));
    expect(body, isNot(contains('name="notes"')));
    expect(body, isNot(contains('name="quality_notes"')));
  });

  test('classify surfaces the backend error and its status code', () async {
    CacaoApi.client = fakeBackend(
      (request) async => http.Response(
        jsonEncode({'detail': 'Session expired or not logged in.'}),
        401,
        headers: {'content-type': 'application/json'},
      ),
    );

    await expectLater(
      CacaoApi.classify(
        bytes: Uint8List.fromList([9]),
        fileName: 'a.jpg',
        batchName: 'x',
      ),
      throwsA(
        isA<ApiException>()
            .having(
              (e) => e.message,
              'message',
              'Session expired or not logged in.',
            )
            .having((e) => e.statusCode, 'statusCode', 401),
      ),
    );
  });

  test(
    'classify reports an unreachable backend instead of failing silently',
    () async {
      CacaoApi.client = fakeBackend(
        (request) async => throw http.ClientException('down'),
      );

      await expectLater(
        CacaoApi.classify(
          bytes: Uint8List.fromList([9]),
          fileName: 'a.jpg',
          batchName: 'x',
        ),
        throwsA(isA<ApiException>()),
      );
    },
  );

  test('the part content type follows the file extension', () async {
    Future<String> send(String fileName) async {
      Uint8List? bodyBytes;

      CacaoApi.client = fakeBackend((request) async {
        bodyBytes = request.bodyBytes;
        return http.Response(
          jsonEncode(payload),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      await CacaoApi.classify(
        bytes: Uint8List.fromList([0]),
        fileName: fileName,
        batchName: 'x',
      );

      return utf8.decode(bodyBytes!);
    }

    expect(
      await send('beans.PNG').then((b) => b.toLowerCase()),
      contains('content-type: image/png'),
    );
    expect(
      await send('beans.jpg').then((b) => b.toLowerCase()),
      contains('content-type: image/jpeg'),
    );
  });

  test('a fallback-ready draft can proceed through the save workflow', () async {
    final submittedDraftIds = <String>[];

    CacaoApi.client = fakeBackend((request) async {
      final path = request.url.path;

      if (request.method == 'GET' &&
          path == '/api/analysis-draft/draft-123') {
        return http.Response(
          jsonEncode({
            'status': 'success',
            'draft_id': 'draft-123',
            'ai_ready': true,
            'ai_status': 'fallback',
            'quality_notes': 'Fallback quality notes',
            'recommendation': 'Fallback recommendation',
            'predicted_class': 'partially_fermented',
            'confidence': 0.71,
            'engine': 'rule_based_fallback',
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }

      if (request.method == 'POST' && path == '/api/submit-analysis') {
        final body = utf8.decode(request.bodyBytes);
        submittedDraftIds.add(
          body.contains('draft-123') ? 'draft-123' : 'unexpected-body',
        );
        return http.Response(
          jsonEncode({
            'status': 'success',
            'saved': true,
            'batch_id': 42,
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }

      return http.Response(
        jsonEncode({'detail': 'Unexpected request: $path'}),
        404,
        headers: {'content-type': 'application/json'},
      );
    });

    final draft = await CacaoApi.getAnalysisDraft(draftId: 'draft-123');

    expect(draft['ai_ready'], true);
    expect(draft['ai_status'], 'fallback');
    expect(draft['quality_notes'], 'Fallback quality notes');
    expect(draft['recommendation'], 'Fallback recommendation');
    expect(draft['predicted_class'], 'partially_fermented');
    expect(draft['confidence'], 0.71);

    // Matches the production _saveDraft() branch: ready drafts, including
    // completed fallbacks, are submitted without further polling.
    if (draft['ai_ready'] == true) {
      final saved = await CacaoApi.submitAnalysis(
        draftId: '${draft['draft_id']}',
      );
      expect(saved['saved'], true);
      expect(saved['batch_id'], 42);
    }

    expect(submittedDraftIds, ['draft-123']);
  });
}
