import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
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

  Future<List<Map<String, dynamic>>> supportCategories() async {
    final decoded = await _requestRaw('GET', '/api/v1/support/categories');
    final data = decoded['data'];
    if (data is! List) return const [];
    return data.map((item) => Map<String, dynamic>.from(item as Map)).toList();
  }

  Future<Map<String, dynamic>> supportTickets({
    int page = 0,
    int size = 20,
    String? status,
    String? search,
  }) {
    final query = <String, String>{
      'page': '$page',
      'size': '$size',
      if (status != null && status.isNotEmpty) 'status': status,
      if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
    };
    final uri = baseUri
        .resolve('/api/v1/support/tickets')
        .replace(queryParameters: query);
    return _request('GET', uri.toString());
  }

  Future<Map<String, dynamic>> getSupportTicket(String ticketId) => _request(
    'GET',
    '/api/v1/support/tickets/${Uri.encodeComponent(ticketId)}',
  );

  Future<Map<String, dynamic>> createSupportTicket(Map<String, dynamic> body) =>
      _request('POST', '/api/v1/support/tickets', body: body);

  Future<Map<String, dynamic>> replyToSupportTicket(
    String ticketId,
    String message,
  ) => _request(
    'POST',
    '/api/v1/support/tickets/${Uri.encodeComponent(ticketId)}/replies',
    body: {'message': message},
  );

  Future<Map<String, dynamic>> agentSupportTickets({
    int page = 0,
    int size = 20,
    String? status,
    String? priority,
    String? search,
  }) {
    final query = <String, String>{
      'page': '$page',
      'size': '$size',
      if (status != null && status.isNotEmpty) 'status': status,
      if (priority != null && priority.isNotEmpty) 'priority': priority,
      if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
    };
    final uri = baseUri
        .resolve('/api/v1/support/agent/tickets')
        .replace(queryParameters: query);
    return _request('GET', uri.toString());
  }

  Future<Map<String, dynamic>> getAgentSupportTicket(String ticketId) =>
      _request(
        'GET',
        '/api/v1/support/agent/tickets/${Uri.encodeComponent(ticketId)}',
      );

  Future<Map<String, dynamic>> updateAgentSupportTicket(
    String ticketId,
    Map<String, dynamic> body,
  ) => _request(
    'PATCH',
    '/api/v1/support/agent/tickets/${Uri.encodeComponent(ticketId)}',
    body: body,
  );

  Future<Map<String, dynamic>> agentReplyToSupportTicket(
    String ticketId, {
    required String message,
    required String visibility,
  }) => _request(
    'POST',
    '/api/v1/support/agent/tickets/${Uri.encodeComponent(ticketId)}/messages',
    body: {'message': message, 'visibility': visibility},
  );

  Future<Map<String, dynamic>> supportNotificationProviderStatus() =>
      _request('GET', '/api/v1/support/notifications/provider-status');

  Future<Map<String, dynamic>> supportSlaReport() =>
      _request('GET', '/api/v1/support/agent/sla/report');

  Future<List<Map<String, dynamic>>> supportSlaPolicies() async {
    final decoded = await _requestRaw(
      'GET',
      '/api/v1/support/agent/sla/policies',
    );
    final data = decoded['data'];
    if (data is! List) return const [];
    return data.map((item) => Map<String, dynamic>.from(item as Map)).toList();
  }

  Future<Map<String, dynamic>> updateSupportSlaPolicy(
    String priority,
    Map<String, dynamic> body,
  ) => _request(
    'PUT',
    '/api/v1/support/agent/sla/policies/${Uri.encodeComponent(priority)}',
    body: body,
  );

  Future<List<Map<String, dynamic>>> supportSlaEscalationRules() async {
    final decoded = await _requestRaw(
      'GET',
      '/api/v1/support/agent/sla/escalations',
    );
    final data = decoded['data'];
    if (data is! List) return const [];
    return data.map((item) => Map<String, dynamic>.from(item as Map)).toList();
  }

  Future<Map<String, dynamic>> updateSupportSlaEscalationRule(
    String priority,
    int level,
    Map<String, dynamic> body,
  ) => _request(
    'PUT',
    '/api/v1/support/agent/sla/escalations/'
        '${Uri.encodeComponent(priority)}/$level',
    body: body,
  );

  Future<List<Map<String, dynamic>>> supportHolidays() async {
    final decoded = await _requestRaw(
      'GET',
      '/api/v1/support/agent/sla/holidays',
    );
    final data = decoded['data'];
    if (data is! List) return const [];
    return data.map((item) => Map<String, dynamic>.from(item as Map)).toList();
  }

  Future<Map<String, dynamic>> putSupportHoliday(String date, String name) =>
      _request(
        'PUT',
        '/api/v1/support/agent/sla/holidays/${Uri.encodeComponent(date)}',
        body: {'date': date, 'name': name},
      );

  Future<void> deleteSupportHoliday(String date) async {
    await _request(
      'DELETE',
      '/api/v1/support/agent/sla/holidays/${Uri.encodeComponent(date)}',
    );
  }

  Future<List<Map<String, dynamic>>> supportAgents() async {
    final decoded = await _requestRaw('GET', '/api/v1/support/agent/agents');
    final data = decoded['data'];
    if (data is! List) return const [];
    return data.map((item) => Map<String, dynamic>.from(item as Map)).toList();
  }

  Future<List<Map<String, dynamic>>> supportAssignees() async {
    final decoded = await _requestRaw('GET', '/api/v1/support/agent/assignees');
    final data = decoded['data'];
    if (data is! List) return const [];
    return data.map((item) => Map<String, dynamic>.from(item as Map)).toList();
  }

  Future<Map<String, dynamic>> upsertSupportAgent(
    String userId,
    Map<String, dynamic> body,
  ) => _request(
    'PUT',
    '/api/v1/support/agent/agents/${Uri.encodeComponent(userId)}',
    body: body,
  );

  Future<Map<String, dynamic>> uploadSupportAttachment({
    required String ticketId,
    required String fileName,
    required List<int> bytes,
  }) async {
    try {
      return await _executeMultipart(
        uri: baseUri.resolve(
          '/api/v1/support/tickets/${Uri.encodeComponent(ticketId)}/attachments',
        ),
        bearerToken: accessToken(),
        deviceId: deviceId,
        requestTimeout: requestTimeout,
        fileName: fileName,
        bytes: bytes,
      );
    } on SyncHttpException catch (error) {
      if (!error.isUnauthorized || onRefreshAccessToken == null) rethrow;
      final refreshedToken = await _refreshSingleFlight();
      if (refreshedToken == null || refreshedToken.isEmpty) rethrow;
      return _executeMultipart(
        uri: baseUri.resolve(
          '/api/v1/support/tickets/${Uri.encodeComponent(ticketId)}/attachments',
        ),
        bearerToken: refreshedToken,
        deviceId: deviceId,
        requestTimeout: requestTimeout,
        fileName: fileName,
        bytes: bytes,
      );
    }
  }

  Future<List<int>> downloadSupportAttachment({
    required String ticketId,
    required String attachmentId,
  }) async {
    final path =
        '/api/v1/support/tickets/${Uri.encodeComponent(ticketId)}/attachments/'
        '${Uri.encodeComponent(attachmentId)}';
    try {
      return await _executeBinary(
        uri: baseUri.resolve(path),
        bearerToken: accessToken(),
        deviceId: deviceId,
        requestTimeout: requestTimeout,
      );
    } on SyncHttpException catch (error) {
      if (!error.isUnauthorized || onRefreshAccessToken == null) rethrow;
      final refreshedToken = await _refreshSingleFlight();
      if (refreshedToken == null || refreshedToken.isEmpty) rethrow;
      return _executeBinary(
        uri: baseUri.resolve(path),
        bearerToken: refreshedToken,
        deviceId: deviceId,
        requestTimeout: requestTimeout,
      );
    }
  }

  Future<Map<String, dynamic>> assistantProviderStatus() =>
      _request('GET', '/api/v1/assistant/provider-status');

  Future<List<Map<String, dynamic>>> listAssistantConversations() async {
    final decoded = await _requestRaw('GET', '/api/v1/assistant/conversations');
    final data = decoded['data'];
    if (data is! List) return const [];
    return data.map((item) => Map<String, dynamic>.from(item as Map)).toList();
  }

  Future<Map<String, dynamic>> getAssistantConversation(
    String conversationId,
  ) => _request(
    'GET',
    '/api/v1/assistant/conversations/${Uri.encodeComponent(conversationId)}',
  );

  Future<void> deleteAssistantConversation(String conversationId) async {
    await _request(
      'DELETE',
      '/api/v1/assistant/conversations/${Uri.encodeComponent(conversationId)}',
    );
  }

  Future<Map<String, dynamic>> askAssistant({
    String? conversationId,
    required String question,
    DateTime? periodStart,
    DateTime? periodEnd,
    String? currencyCode,
  }) => _request(
    'POST',
    '/api/v1/assistant/messages',
    body: {
      if (conversationId != null && conversationId.isNotEmpty)
        'conversationId': conversationId,
      'question': question,
      if (periodStart != null) 'periodStart': _dateOnly(periodStart),
      if (periodEnd != null) 'periodEnd': _dateOnly(periodEnd),
      if (currencyCode != null && currencyCode.isNotEmpty)
        'currencyCode': currencyCode,
    },
  );

  Future<Map<String, dynamic>> assistantInsights({
    DateTime? periodStart,
    DateTime? periodEnd,
    String? currencyCode,
  }) {
    final query = <String, String>{};
    if (periodStart != null) query['periodStart'] = _dateOnly(periodStart);
    if (periodEnd != null) query['periodEnd'] = _dateOnly(periodEnd);
    if (currencyCode != null && currencyCode.isNotEmpty) {
      query['currencyCode'] = currencyCode;
    }
    final uri = Uri(
      path: '/api/v1/assistant/insights',
      queryParameters: query.isEmpty ? null : query,
    ).toString();
    return _request('GET', uri);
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

  Future<Map<String, dynamic>> stageStatementBatch({
    required String accountId,
    required String fileName,
    required String formatType,
    required String sha256,
    required List<Map<String, dynamic>> rows,
  }) => _request(
    'POST',
    '/api/v1/statements/batches',
    body: {
      'accountId': accountId,
      'fileName': fileName,
      'formatType': formatType,
      'sha256': sha256,
      'rows': rows,
    },
  );

  Future<Map<String, dynamic>> getStatementBatch(String batchId) => _request(
    'GET',
    '/api/v1/statements/batches/${Uri.encodeComponent(batchId)}',
  );

  Future<List<Map<String, dynamic>>> listStatementRows(String batchId) async {
    final decoded = await _requestRaw(
      'GET',
      '/api/v1/statements/batches/${Uri.encodeComponent(batchId)}/rows',
    );
    final data = decoded['data'];
    if (data is! List) return const [];
    return data.map((item) => Map<String, dynamic>.from(item as Map)).toList();
  }

  Future<Map<String, dynamic>> confirmStatementBatch({
    required String batchId,
    required List<String> stagingIds,
  }) => _request(
    'POST',
    '/api/v1/statements/batches/${Uri.encodeComponent(batchId)}/confirm',
    body: {'stagingIds': stagingIds},
  );

  Future<Map<String, dynamic>> suggestCategories({
    String? merchant,
    String? description,
    String? referenceNumber,
  }) => _request(
    'POST',
    '/api/v1/categorization/suggest',
    body: {
      'merchant': ?merchant,
      'description': ?description,
      'referenceNumber': ?referenceNumber,
    },
  );

  Future<Map<String, dynamic>> forecastingRunway({DateTime? asOfDate}) {
    final uri = asOfDate == null
        ? '/api/v1/forecasting/runway'
        : '/api/v1/forecasting/runway?asOfDate=${_dateOnly(asOfDate)}';
    return _request('GET', uri);
  }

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
  }) => _request(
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
  ) => _request('PUT', '/api/v1/accounts/$accountId', body: body);

  Future<Map<String, dynamic>> patchAccountRemote(
    String accountId,
    Map<String, dynamic> body,
  ) => _request('PATCH', '/api/v1/accounts/$accountId', body: body);

  Future<Map<String, dynamic>> updateAccountStatusRemote(
    String accountId,
    String status,
  ) => _request(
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
  }) => _request(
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

  static Future<Map<String, dynamic>> _executeMultipart({
    required Uri uri,
    required String? bearerToken,
    required String? deviceId,
    required Duration requestTimeout,
    required String fileName,
    required List<int> bytes,
  }) async {
    final boundary =
        'pf_${DateTime.now().microsecondsSinceEpoch}_${Random.secure().nextInt(1 << 32)}';
    final safeName = fileName.replaceAll(RegExp(r'["\r\n]'), '_');
    final requestClient = HttpClient()..connectionTimeout = requestTimeout;
    try {
      final request = await requestClient.postUrl(uri).timeout(requestTimeout);
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      request.headers.contentType = ContentType(
        'multipart',
        'form-data',
        parameters: {'boundary': boundary},
      );
      if (bearerToken != null && bearerToken.isNotEmpty) {
        request.headers.set(
          HttpHeaders.authorizationHeader,
          'Bearer $bearerToken',
        );
      }
      if (deviceId != null && deviceId.isNotEmpty) {
        request.headers.set('X-Device-Id', deviceId);
      }
      request.add(
        utf8.encode(
          '--$boundary\r\n'
          'Content-Disposition: form-data; name="file"; filename="$safeName"\r\n'
          'Content-Type: application/octet-stream\r\n\r\n',
        ),
      );
      request.add(bytes);
      request.add(utf8.encode('\r\n--$boundary--\r\n'));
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
      return Map<String, dynamic>.from(decoded['data'] as Map? ?? decoded);
    } finally {
      requestClient.close(force: true);
    }
  }

  static Future<List<int>> _executeBinary({
    required Uri uri,
    required String? bearerToken,
    required String? deviceId,
    required Duration requestTimeout,
  }) async {
    final requestClient = HttpClient()..connectionTimeout = requestTimeout;
    try {
      final request = await requestClient.getUrl(uri).timeout(requestTimeout);
      request.headers.set(HttpHeaders.acceptHeader, '*/*');
      if (bearerToken != null && bearerToken.isNotEmpty) {
        request.headers.set(
          HttpHeaders.authorizationHeader,
          'Bearer $bearerToken',
        );
      }
      if (deviceId != null && deviceId.isNotEmpty) {
        request.headers.set('X-Device-Id', deviceId);
      }
      final response = await request.close().timeout(requestTimeout);
      final content = await response
          .fold<List<int>>(<int>[], (bytes, chunk) => bytes..addAll(chunk))
          .timeout(requestTimeout);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        final decoded = content.isEmpty
            ? <String, dynamic>{}
            : Map<String, dynamic>.from(
                jsonDecode(utf8.decode(content)) as Map,
              );
        throw SyncHttpException(
          response.statusCode,
          request.uri,
          errorCode: decoded['code'] as String?,
          serverMessage: decoded['message'] as String?,
        );
      }
      return content;
    } finally {
      requestClient.close(force: true);
    }
  }
}
