import 'dart:convert';

import 'package:cacao/models/models.dart';
import 'package:cacao/services/api_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_backend.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({
      'cacao_auth_token': 'admin-test-token',
    });
  });

  test('Admin profile details use GET and return the user payload', () async {
    http.Request? seen;
    CacaoApi.client = fakeBackend((request) async {
      seen = request;
      return http.Response(
        jsonEncode({
          'status': 'success',
          'user': {
            'id': 42,
            'full_name': 'Test Farmer',
            'email': 'farmer@example.com',
            'address': 'Cacao Road',
          },
        }),
        200,
        headers: {'content-type': 'application/json'},
      );
    });

    final user = await CacaoApi.fetchAdminUserProfile(42);

    expect(user['full_name'], 'Test Farmer');
    expect(user['address'], 'Cacao Road');
    expect(seen?.method, 'GET');
    expect(seen?.url.path, '/api/admin/users/42');
    expect(seen?.headers['authorization'], 'Bearer admin-test-token');
  });

  test('Admin profile requests surface backend errors', () async {
    CacaoApi.client = fakeBackend(
      (request) async => http.Response(
        jsonEncode({'detail': 'User account not found.'}),
        404,
        headers: {'content-type': 'application/json'},
      ),
    );

    await expectLater(
      CacaoApi.fetchAdminUserProfile(99),
      throwsA(
        isA<ApiException>()
            .having(
              (error) => error.message,
              'message',
              'User account not found.',
            )
            .having((error) => error.statusCode, 'statusCode', 404),
      ),
    );
  });

  test(
    'Admin account deletion uses DELETE and surfaces backend errors',
    () async {
      http.Request? seen;
      CacaoApi.client = fakeBackend((request) async {
        seen = request;
        return http.Response(
          jsonEncode({'detail': 'You cannot delete your own account.'}),
          400,
          headers: {'content-type': 'application/json'},
        );
      });

      await expectLater(
        CacaoApi.deleteAdminUser(7),
        throwsA(
          isA<ApiException>()
              .having(
                (error) => error.message,
                'message',
                'You cannot delete your own account.',
              )
              .having((error) => error.statusCode, 'statusCode', 400),
        ),
      );
      expect(seen?.method, 'DELETE');
      expect(seen?.url.path, '/api/admin/users/7');
    },
  );

  test('batch API mapping retains the latest saved image URL', () {
    final batch = Batch.fromApi({
      'id': 17,
      'name': 'North Plot 001',
      'latest_image_url': '/uploads/cut-test.jpg',
      'created_at': '2026-11-28T00:00:00Z',
    });

    expect(batch.imageUrl, '/uploads/cut-test.jpg');
  });
}
