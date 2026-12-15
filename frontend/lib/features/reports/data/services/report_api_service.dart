import 'dart:convert';
import 'package:http/http.dart' as http;

class ReportApiService {
  static const String baseUrl =
      'http://localhost:8080/api/v1/reports';

  Future<Map<String, dynamic>> getSummary({
    required String token,
    required String startDate,
    required String endDate,
    String currencyCode = 'INR',
  }) async {
    final url = Uri.parse('$baseUrl/summary').replace(
      queryParameters: {
        'startDate': startDate,
        'endDate': endDate,
        'currencyCode': currencyCode,
      },
    );

    final response = await http.get(
      url,
      headers: {
        'Authorization': 'Bearer $token',
        'Accept': 'application/json',
      },
    );

    if (response.statusCode == 200) {
      final result =
          jsonDecode(response.body) as Map<String, dynamic>;

      final data = result['data'] ?? result;

      return Map<String, dynamic>.from(data as Map);
    }

    if (response.statusCode == 401) {
      throw Exception('Backend login required');
    }

    throw Exception(
      'Failed to load report: ${response.statusCode}',
    );
  }
}