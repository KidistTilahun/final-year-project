import 'dart:convert';

import 'api_client.dart';

class StudentStatementService {
  Future<Map<String, dynamic>> getCostBreakdown() async {
    // 使用正确的API端点路径
    final response = await ApiClient.getWithAuth('/api/student/cost-breakdown');

    if (response.statusCode == 404) {
      // 如果返回404，提供更友好的错误信息
      throw Exception('No cost-sharing configuration found for your department. Please contact the registrar office.');
    }

    if (response.statusCode != 200) {
      throw Exception('Failed to load cost breakdown: ${response.statusCode}');
    }

    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  Future<List<dynamic>> getPayments() async {
    final response = await ApiClient.getWithAuth('/api/student/payments');
    final body = jsonDecode(response.body) as Map<String, dynamic>;
    return body['payments'] as List<dynamic>? ?? [];
  }

  Future<void> acceptStatement() async {
    await ApiClient.postWithAuth(
      '/api/student/statement/accept',
      body: jsonEncode({}),
    );
  }

  Future<void> logStatementDownload({String format = 'PDF'}) async {
    await ApiClient.postWithAuth(
      '/api/student/statement/log-download',
      body: jsonEncode({
        'format': format,
      }),
    );
  }
}
