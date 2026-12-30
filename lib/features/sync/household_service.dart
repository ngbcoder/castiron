import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

class HouseholdException implements Exception {
  const HouseholdException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// A server-issued household invite code.
class CreatedInvite {
  const CreatedInvite({
    required this.code,
    required this.householdId,
    required this.joinUrl,
    this.emailed = false,
  });

  final String code;
  final String householdId;
  final String joinUrl;
  final bool emailed;
}

/// Calls the edge API's household invite/join endpoints with the signed-in
/// user's JWT. Plain Dart (injectable HTTP client) for unit testing.
class HouseholdService {
  HouseholdService({http.Client? httpClient})
    : _client = httpClient ?? http.Client();

  final http.Client _client;

  Future<CreatedInvite> createInvite({
    required String accessToken,
    required String householdId,
    required String syncBaseUrl,
  }) async {
    final body = await _post('$syncBaseUrl/api/household/invite', accessToken, {
      'householdId': householdId,
    });
    return CreatedInvite(
      code: body['code'] as String? ?? '',
      householdId: body['householdId'] as String? ?? householdId,
      joinUrl: body['joinUrl'] as String? ?? '',
      emailed: body['emailed'] as bool? ?? false,
    );
  }

  Future<CreatedInvite> createEmailInvite({
    required String accessToken,
    required String householdId,
    required String email,
    required String syncBaseUrl,
  }) async {
    final body = await _post('$syncBaseUrl/api/household/invite-email', accessToken, {
      'householdId': householdId,
      'email': email,
    });
    return CreatedInvite(
      code: body['code'] as String? ?? '',
      householdId: body['householdId'] as String? ?? householdId,
      joinUrl: body['joinUrl'] as String? ?? '',
      emailed: body['emailed'] as bool? ?? false,
    );
  }

  /// Redeems [code]; returns the household ID joined.
  Future<String> joinHousehold({
    required String accessToken,
    required String code,
    required String syncBaseUrl,
  }) async {
    final body = await _post('$syncBaseUrl/api/household/join', accessToken, {
      'code': code,
    });
    final householdId = body['householdId'] as String?;
    if (householdId == null || householdId.isEmpty) {
      throw const HouseholdException(
        'The server did not return a household ID.',
      );
    }
    return householdId;
  }

  Future<Map<String, dynamic>> _post(
    String url,
    String accessToken,
    Map<String, dynamic> payload,
  ) async {
    final response = await _client.post(
      Uri.parse(url),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $accessToken',
      },
      body: json.encode(payload),
    );
    Map<String, dynamic> body = {};
    try {
      final decoded = json.decode(response.body);
      if (decoded is Map<String, dynamic>) body = decoded;
    } catch (_) {
      // Non-JSON response body.
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw HouseholdException(
        body['error'] as String? ??
            body['message'] as String? ??
            'Request failed (HTTP ${response.statusCode}).',
      );
    }
    return body;
  }
}

final householdServiceProvider = Provider<HouseholdService>((ref) {
  return HouseholdService();
});
