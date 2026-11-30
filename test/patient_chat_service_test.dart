import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:flowcare_mobile/core/network/api_client.dart';
import 'package:flowcare_mobile/services/patient_chat_service.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  tearDown(() => ApiClient.setAuthToken(null));

  test('sends an authenticated patient question and reads the reply', () async {
    ApiClient.setAuthToken('patient-token');
    final client = ApiClient(
      baseUrl: 'http://localhost/api/v1',
      client: MockClient((request) async {
        expect(request.url.path, '/api/v1/patients/me/chat');
        expect(request.headers['authorization'], 'Bearer patient-token');
        expect(jsonDecode(request.body), {
          'message': 'Tôi khám ở đâu?',
          'sessionId': 'session-1',
        });
        return http.Response(
          jsonEncode({
            'success': true,
            'data': {
              'answer': 'Phòng 1',
              'emergency': true,
              'sources': [
                {'doc': 'Hướng dẫn', 'snippet': 'Thông tin'},
              ],
              'cards': [
                {'type': 'queue', 'number': 3},
              ],
            },
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    final reply = await PatientChatService(client: client)
        .ask('Tôi khám ở đâu?', 'session-1');
    expect(reply.answer, 'Phòng 1');
    expect(reply.emergency, isTrue);
    expect(reply.cards.single['number'], 3);
    expect(reply.sources.single['doc'], 'Hướng dẫn');
    client.close();
  });

  test('uses 30-second timeout by default for assistant calls', () {
    final service = PatientChatService();
    expect(service.timeout, const Duration(seconds: 30));
  });

  test('maps 503 ASSISTANT_NOT_CONFIGURED to friendly message without 503', () async {
    ApiClient.setAuthToken('patient-token');
    final client = ApiClient(
      baseUrl: 'http://localhost/api/v1',
      client: MockClient(
        (_) async => http.Response(
          jsonEncode({
            'success': false,
            'message': 'Trợ lý đang bận, vui lòng thử lại sau.',
            'errors': ['ASSISTANT_NOT_CONFIGURED'],
          }),
          503,
          headers: {'content-type': 'application/json'},
        ),
      ),
    );
    addTearDown(client.close);

    await expectLater(
      PatientChatService(client: client).ask('lượt khám của tôi là gì', 's1'),
      throwsA(
        predicate<Object>(
          (e) =>
              patientChatErrorMessage(e) ==
                  'Trợ lý hiện chưa được kích hoạt trên máy chủ. Vui lòng thử lại sau hoặc liên hệ quầy tiếp đón.' &&
              !patientChatErrorMessage(e).contains('503'),
        ),
      ),
    );
  });

  test('maps 503 ASSISTANT_UNAVAILABLE and 429 ASSISTANT_RATE_LIMITED', () async {
    ApiClient.setAuthToken('patient-token');
    final unavailableClient = ApiClient(
      baseUrl: 'http://localhost/api/v1',
      client: MockClient(
        (_) async => http.Response(
          jsonEncode({
            'success': false,
            'message': 'Trợ lý đang bận, vui lòng thử lại sau.',
            'errors': ['ASSISTANT_UNAVAILABLE'],
          }),
          503,
          headers: {'content-type': 'application/json'},
        ),
      ),
    );
    addTearDown(unavailableClient.close);

    await expectLater(
      PatientChatService(client: unavailableClient).ask('hi', 's1'),
      throwsA(
        predicate<Object>(
          (e) =>
              patientChatErrorMessage(e) ==
              'Trợ lý tạm thời không phản hồi. Vui lòng thử lại sau ít phút.',
        ),
      ),
    );

    final rateLimitedClient = ApiClient(
      baseUrl: 'http://localhost/api/v1',
      client: MockClient(
        (_) async => http.Response(
          jsonEncode({
            'success': false,
            'message':
                'Bạn đã hỏi quá nhiều trong thời gian ngắn, vui lòng thử lại sau ít phút.',
            'errors': ['ASSISTANT_RATE_LIMITED'],
          }),
          429,
          headers: {'content-type': 'application/json'},
        ),
      ),
    );
    addTearDown(rateLimitedClient.close);

    await expectLater(
      PatientChatService(client: rateLimitedClient).ask('hi', 's1'),
      throwsA(
        predicate<Object>(
          (e) =>
              patientChatErrorMessage(e) ==
              'Bạn đã hỏi quá nhiều trong thời gian ngắn, vui lòng thử lại sau ít phút.',
        ),
      ),
    );
  });
}
