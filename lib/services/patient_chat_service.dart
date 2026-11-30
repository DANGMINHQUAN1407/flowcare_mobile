import '../core/network/api_client.dart';
import '../core/network/api_exceptions.dart';

class PatientChatReply {
  final String answer;
  final bool emergency;
  final List<Map<String, dynamic>> sources;
  final List<Map<String, dynamic>> cards;

  PatientChatReply.fromJson(Map<String, dynamic> json)
    : answer = json['answer'] as String,
      emergency = json['emergency'] as bool? ?? false,
      sources = (json['sources'] as List? ?? []).cast<Map<String, dynamic>>(),
      cards = (json['cards'] as List? ?? []).cast<Map<String, dynamic>>();
}

String patientChatErrorMessage(Object error) {
  if (error is ApiException) {
    final codes = error.codes;
    if (codes.contains('ASSISTANT_NOT_CONFIGURED')) {
      return 'Trợ lý hiện chưa được kích hoạt trên máy chủ. Vui lòng thử lại sau hoặc liên hệ quầy tiếp đón.';
    }
    if (codes.contains('ASSISTANT_UNAVAILABLE') || error.statusCode == 503) {
      return 'Trợ lý tạm thời không phản hồi. Vui lòng thử lại sau ít phút.';
    }
    if (codes.contains('ASSISTANT_RATE_LIMITED') || error.statusCode == 429) {
      final msg = error.message.trim();
      return msg.isNotEmpty
          ? msg
          : 'Bạn đã hỏi quá nhiều trong thời gian ngắn, vui lòng thử lại sau ít phút.';
    }
  }
  return patientErrorMessage(
    error,
    fallback: 'Không thể kết nối trợ lý. Vui lòng thử lại.',
  );
}

class PatientChatService {
  static const Duration chatTimeout = Duration(seconds: 30);

  final ApiClient _client;
  PatientChatService({ApiClient? client})
    : _client = client ?? ApiClient(timeout: chatTimeout);

  Duration get timeout => _client.timeout;

  Future<PatientChatReply> ask(String message, String sessionId) async {
    final response = await _client.post<PatientChatReply>(
      '/patients/me/chat',
      body: {'message': message, 'sessionId': sessionId},
      fromJsonT: (json) =>
          PatientChatReply.fromJson(json as Map<String, dynamic>),
    );
    if (response.data == null) {
      throw ApiException('Trợ lý chưa trả lời. Vui lòng thử lại.');
    }
    return response.data!;
  }
}
