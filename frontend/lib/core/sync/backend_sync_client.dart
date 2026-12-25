import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'backend_session_storage.dart';

class SyncHttpException implements Exception {
  final int statusCode;
  final Uri uri;
  final String? errorCode;
  final String? serverMessage;

  const SyncHttpException(
    this.statusCode,
    this.uri, {
    this.errorCode,
    this.serverMessage,
  });

  bool get isUnauthorized => statusCode == 401;
  bool get isForbidden => statusCode == 403;
  bool get isConflict => statusCode == 409;
  bool get isRetryable =>
      statusCode == 408 || statusCode == 429 || statusCode >= 500;

  @override
  String toString() =>
      'Sync request failed ($statusCode${errorCode != null ? ' $errorCode' : ''}) for $uri';
}

class BackendSyncClient {
  final Uri baseUri;
  final String Function() accessToken;
  final String deviceId;
  final Duration requestTimeout;
  final Future<String?> Function()? onRefreshAccessToken;

  Future<String?>? _activeRefresh;

  BackendSyncClient({
    required this.baseUri,
    required this.accessToken,
    required this.deviceId,
    this.requestTimeout = const Duration(seconds: 15),
    this.onRefreshAccessToken,
  });

  factory BackendSyncClient.forSession({
    required BackendSyncSession initialSession,
    required BackendSessionStorage sessionStorage,
    Duration requestTimeout = const Duration(seconds: 15),
  }) {
    var current = initialSession;
    return BackendSyncClient(
      baseUri: Uri.parse(initialSession.baseUrl),
      accessToken: () => current.accessToken,
      deviceId: initialSession.deviceId,
      requestTimeout: requestTimeout,
      onRefreshAccessToken: () async {
        final persisted = await sessionStorage.readSession(
          current.localOwnerId,
        );
        final active = persisted ?? current;
        final refreshed = await refreshSession(
          baseUri: Uri.parse(active.baseUrl),
          localOwnerId: active.localOwnerId,
          deviceId: active.deviceId,
          refreshToken: active.refreshToken,
          requestTimeout: requestTimeout,
        );
        current = refreshed;
        await sessionStorage.writeSession(refreshed);
        return refreshed.accessToken;
      },
    );
  }

  static Future<BackendSyncSession> register({
    required Uri baseUri,
    required String localOwnerId,
    required String email,
    required String password,
    required String fullName,
    required String deviceId,
    required String platform,
    String? displayName,
    Duration requestTimeout = const Duration(seconds: 15),
  }) async {
    final data = await _rawRequest(
      method: 'POST',
      uri: baseUri.resolve('/api/v1/auth/register'),
      requestTimeout: requestTimeout,
      body: {
        'email': email,
        'password': password,
        'fullName': fullName,
        'device': {
          'deviceId': deviceId,
          'platform': platform,
          if (displayName != null && displayName.isNotEmpty)
            'displayName': displayName,
        },
      },
    );
    return _sessionFromAuthPayload(
      localOwnerId: localOwnerId,
      deviceId: deviceId,
      baseUri: baseUri,
      data: data,
    );
  }

  static Future<BackendSyncSession> login({
    required Uri baseUri,
    required String localOwnerId,
    required String email,
    required String password,
    required String deviceId,
    required String platform,
    String? displayName,
    Duration requestTimeout = const Duration(seconds: 15),
  }) async {
    final data = await _rawRequest(
      method: 'POST',
      uri: baseUri.resolve('/api/v1/auth/login'),
      requestTimeout: requestTimeout,
      body: {
        'email': email,
        'password': password,
        'device': {
          'deviceId': deviceId,
          'platform': platform,
          if (displayName != null && displayName.isNotEmpty)
            'displayName': displayName,
        },
      },
    );
    return _sessionFromAuthPayload(
      localOwnerId: localOwnerId,
      deviceId: deviceId,
      baseUri: baseUri,
      data: data,
    );
  }

  static Future<BackendSyncSession> refreshSession({
    required Uri baseUri,
    required String localOwnerId,
    required String deviceId,
    required String refreshToken,
    Duration requestTimeout = const Duration(seconds: 15),
  }) async {
    final data = await _rawRequest(
      method: 'POST',
      uri: baseUri.resolve('/api/v1/auth/refresh'),
      requestTimeout: requestTimeout,
      body: {'refreshToken': refreshToken},
    );
    return _sessionFromAuthPayload(
      localOwnerId: localOwnerId,
      deviceId: deviceId,
      baseUri: baseUri,
      data: data,
    );
  }

  static BackendSyncSession _sessionFromAuthPayload({
    required String localOwnerId,
    required String deviceId,
    required Uri baseUri,
    required Map<String, dynamic> data,
  }) {
    final user = Map<String, dynamic>.from(data['user'] as Map);
    final expiresRaw = data['accessTokenExpiresAt'] as String?;
    return BackendSyncSession(
      localOwnerId: localOwnerId,
      remoteOwnerId: user['id'] as String,
      remoteEmail: (user['email'] as String?) ?? '',
      remoteFullName: (user['fullName'] as String?) ?? '',
      deviceId: deviceId,
      baseUrl: baseUri.toString(),
      accessToken: data['accessToken'] as String,
      refreshToken: data['refreshToken'] as String,
      accessTokenExpiresAt: expiresRaw == null
          ? null
          : DateTime.tryParse(expiresRaw)?.toUtc(),
    );
  }

  Future<void> logout(String refreshToken) async {
    await _request(
      'POST',
      '/api/v1/auth/logout',
      body: {'refreshToken': refreshToken},
    );
  }

  Future<List<Map<String, dynamic>>> listDevices() async {
    final decoded = await _requestRaw('GET', '/api/v1/devices');
    final data = decoded['data'];
    if (data is List) {
      return data.map((e) => Map<String, dynamic>.from(e as Map)).toList();
    }
    return const [];
  }

  Future<void> revokeDevice(String targetDeviceId) async {
    await _request('DELETE', '/api/v1/devices/$targetDeviceId');
  }

  Future<List<Map<String, dynamic>>> push(
    List<Map<String, dynamic>> operations,
  ) async {
    final response = await _request(
      'POST',
      '/api/v1/sync/push',
      body: {'operations': operations},
    );
    return (response['results'] as List)
        .map((item) => Map<String, dynamic>.from(item as Map))
        .toList();
  }

  Future<Map<String, dynamic>> pull({
    required int cursor,
    int limit = 100,
  }) async {
    return _request('GET', '/api/v1/sync/pull?cursor=$cursor&limit=$limit');
  }

  Future<Map<String, dynamic>> status() async {
    return _request('GET', '/api/v1/sync/status');
  }

  Future<Map<String, dynamic>> dashboardSummary({
    required DateTime startDate,
    required DateTime endDate,
  }) async {
    return _request(
      'GET',
      dashboardSummaryUri(
        baseUri: baseUri,
        startDate: startDate,
        endDate: endDate,
      ).toString(),
    );
  }

  static Uri dashboardSummaryUri({
    required Uri baseUri,
    required DateTime startDate,
    required DateTime endDate,
  }) => baseUri
      .resolve('/api/v1/dashboard')
      .replace(
        queryParameters: {
          'startDate': _dateOnly(startDate),
          'endDate': _dateOnly(endDate),
        },
      );

  static String _dateOnly(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

  Future<Map<String, dynamic>> acknowledge(int cursor) async {
    return _request(
      'POST',
      '/api/v1/sync/acknowledge',
      body: {'cursor': cursor},
    );
  }

  Future<List<Map<String, dynamic>>> fetchAccountTypes() async {
    final decoded = await _requestRaw('GET', '/api/v1/accounts/types');
    final data = decoded['data'];
    if (data is List) {
      return data.map((e) => Map<String, dynamic>.from(e as Map)).toList();
    }
    return const [];
  }

  Future<List<Map<String, dynamic>>> listAccounts({
    String? status,
    String? type,
    String? currencyCode,
    String? search,
  }) async {
    final query = <String, String>{
      if (status != null && status.isNotEmpty) 'status': status,
      if (type != null && type.isNotEmpty) 'type': type,
      if (currencyCode != null && currencyCode.isNotEmpty)
        'currencyCode': currencyCode,
      if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
    };
    final uri = baseUri
        .resolve('/api/v1/accounts')
        .replace(queryParameters: query.isEmpty ? null : query);
    final decoded = await _requestRaw('GET', uri.toString());
    final data = decoded['data'];
    if (data is List) {
      return data.map((e) => Map<String, dynamic>.from(e as Map)).toList();
    }
    return const [];
  }

  Future<Map<String, dynamic>> listAccountsPaged({
    int page = 0,
    int size = 20,
    String? status,
    String? type,
    String? currencyCode,
    String? search,
  }) async {
    final query = <String, String>{
      'page': '$page',
      'size': '$size',
      if (status != null && status.isNotEmpty) 'status': status,
      if (type != null && type.isNotEmpty) 'type': type,
      if (currencyCode != null && currencyCode.isNotEmpty)
        'currencyCode': currencyCode,
      if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
    };
    final uri = baseUri
        .resolve('/api/v1/accounts/paged')
        .replace(queryParameters: query);
    return _request('GET', uri.toString());
  }

  Future<Map<String, dynamic>> getAccount(String accountId) =>
      _request('GET', '/api/v1/accounts/$accountId');

  Future<Map<String, dynamic>> createAccountRemote(
    Map<String, dynamic> body, {
    String? idempotencyKey,
  }) =>
      _request(
        'POST',
        '/api/v1/accounts',
        body: body,
        extraHeaders: idempotencyKey != null
            ? {'Idempotency-Key': idempotencyKey}
            : null,
      );

  Future<Map<String, dynamic>> updateAccountRemote(
    String accountId,
    Map<String, dynamic> body,
  ) =>
      _request('PUT', '/api/v1/accounts/$accountId', body: body);

  Future<Map<String, dynamic>> patchAccountRemote(
    String accountId,
    Map<String, dynamic> body,
  ) =>
      _request('PATCH', '/api/v1/accounts/$accountId', body: body);

  Future<Map<String, dynamic>> updateAccountStatusRemote(
    String accountId,
    String status,
  ) =>
      _request(
        'PATCH',
        '/api/v1/accounts/$accountId/status',
        body: {'status': status},
      );

  Future<void> deleteAccountRemote(String accountId) async {
    await _request('DELETE', '/api/v1/accounts/$accountId');
  }

  Future<Map<String, dynamic>> adjustAccountBalanceRemote(
    String accountId,
    Map<String, dynamic> body, {
    String? idempotencyKey,
  }) =>
      _request(
        'POST',
        '/api/v1/accounts/$accountId/adjustments',
        body: body,
        extraHeaders: idempotencyKey != null
            ? {'Idempotency-Key': idempotencyKey}
            : null,
      );

  Future<List<Map<String, dynamic>>> listAccountAdjustmentsRemote(
    String accountId,
  ) async {
    final decoded = await _requestRaw(
      'GET',
      '/api/v1/accounts/$accountId/adjustments',
    );
    final data = decoded['data'];
    if (data is List) {
      return data.map((e) => Map<String, dynamic>.from(e as Map)).toList();
    }
    return const [];
  }

  Future<Map<String, dynamic>> reconcileAccountRemote(String accountId) =>
      _request('GET', '/api/v1/accounts/$accountId/reconciliation');

  Future<Map<String, dynamic>> getMyProfile() =>
      _request('GET', '/api/v1/users/me');

  Future<Map<String, dynamic>> updateMyProfile({
    required String fullName,
    required String email,
    required String username,
  }) => _request(
    'PUT',
    '/api/v1/users/me',
    body: {'fullName': fullName, 'email': email, 'username': username},
  );

  Future<void> changeMyPassword({
    required String currentPassword,
    required String newPassword,
    required String confirmPassword,
  }) async {
    await _request(
      'POST',
      '/api/v1/users/me/password',
      body: {
        'currentPassword': currentPassword,
        'newPassword': newPassword,
        'confirmPassword': confirmPassword,
      },
    );
  }

  Future<Map<String, dynamic>> _request(
    String method,
    String path, {
    Map<String, dynamic>? body,
    Map<String, String>? extraHeaders,
  }) async {
    final decoded = await _requestRaw(
      method,
      path,
      body: body,
      extraHeaders: extraHeaders,
    );
    return Map<String, dynamic>.from(decoded['data'] as Map? ?? decoded);
  }

  Future<Map<String, dynamic>> _requestRaw(
    String method,
    String path, {
    Map<String, dynamic>? body,
    Map<String, String>? extraHeaders,
    bool allowRefresh = true,
  }) async {
    var token = accessToken();
    try {
      return await _executeHttp(
        method: method,
        uri: baseUri.resolve(path),
        bearerToken: token,
        deviceId: deviceId,
        requestTimeout: requestTimeout,
        body: body,
        extraHeaders: extraHeaders,
      );
    } on SyncHttpException catch (error) {
      if (allowRefresh &&
          error.isUnauthorized &&
          onRefreshAccessToken != null) {
        final refreshedToken = await _refreshSingleFlight();
        if (refreshedToken != null && refreshedToken.isNotEmpty) {
          return _executeHttp(
            method: method,
            uri: baseUri.resolve(path),
            bearerToken: refreshedToken,
            deviceId: deviceId,
            requestTimeout: requestTimeout,
            body: body,
            extraHeaders: extraHeaders,
          );
        }
      }
      rethrow;
    }
  }

  Future<String?> _refreshSingleFlight() async {
    final inProgress = _activeRefresh;
    if (inProgress != null) return inProgress;
    final future = onRefreshAccessToken!();
    _activeRefresh = future;
    try {
      return await future;
    } finally {
      _activeRefresh = null;
    }
  }

  static Future<Map<String, dynamic>> _rawRequest({
    required String method,
    required Uri uri,
    required Duration requestTimeout,
    Map<String, dynamic>? body,
  }) async {
    final decoded = await _executeHttp(
      method: method,
      uri: uri,
      bearerToken: null,
      deviceId: null,
      requestTimeout: requestTimeout,
      body: body,
    );
    return Map<String, dynamic>.from(decoded['data'] as Map? ?? decoded);
  }

  static Future<Map<String, dynamic>> _executeHttp({
    required String method,
    required Uri uri,
    required String? bearerToken,
    required String? deviceId,
    required Duration requestTimeout,
    Map<String, dynamic>? body,
    Map<String, String>? extraHeaders,
  }) async {
    final client = HttpClient()..connectionTimeout = requestTimeout;
    try {
      final request = await client.openUrl(method, uri).timeout(requestTimeout);
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      request.headers.set(HttpHeaders.contentTypeHeader, 'application/json');
      if (bearerToken != null && bearerToken.isNotEmpty) {
        request.headers.set(
          HttpHeaders.authorizationHeader,
          'Bearer $bearerToken',
        );
      }
      if (deviceId != null && deviceId.isNotEmpty) {
        request.headers.set('X-Device-Id', deviceId);
      }
      extraHeaders?.forEach((key, value) {
        request.headers.set(key, value);
      });
      if (body != null) {
        request.write(jsonEncode(body));
      }
      final response = await request.close().timeout(requestTimeout);
      final text = await response
          .transform(utf8.decoder)
          .join()
          .timeout(requestTimeout);
      final dynamic parsed = text.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(text);
      final decoded = parsed is Map
          ? Map<String, dynamic>.from(parsed)
          : <String, dynamic>{'data': parsed};
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw SyncHttpException(
          response.statusCode,
          request.uri,
          errorCode: decoded['code'] as String?,
          serverMessage: decoded['message'] as String?,
        );
      }
      return decoded;
    } finally {
      client.close(force: true);
    }
  }
}
