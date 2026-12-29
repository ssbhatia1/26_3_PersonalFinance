import '../../../../core/database/app_database.dart';
import '../../../../core/sync/backend_session_storage.dart';
import '../../../../core/sync/backend_sync_client.dart';
import '../services/support_diagnostics_service.dart';

class HelpdeskNotLinkedException implements Exception {
  const HelpdeskNotLinkedException();

  @override
  String toString() =>
      'Connect a backend account to submit and track live support tickets.';
}

class HelpdeskIdentityMismatchException implements Exception {
  const HelpdeskIdentityMismatchException();

  @override
  String toString() =>
      'The connected backend account does not match this local profile.';
}

class RemoteHelpdeskRepository {
  final AppDatabase database;
  final BackendSessionStorage sessionStorage;
  final SupportDiagnosticsService diagnosticsService;

  RemoteHelpdeskRepository({
    required this.database,
    required this.sessionStorage,
    SupportDiagnosticsService? diagnosticsService,
  }) : diagnosticsService =
           diagnosticsService ?? SupportDiagnosticsService(database);

  Future<BackendSyncClient?> clientForOwner(String localOwnerId) async {
    final db = await database.database;
    final links = await db.query(
      'sync_account_links',
      where: 'local_owner_id = ?',
      whereArgs: [localOwnerId],
      limit: 1,
    );
    if (links.isEmpty) return null;

    final link = links.single;
    final remoteOwnerId = link['remote_owner_id'] as String?;
    if (remoteOwnerId == null || remoteOwnerId.isEmpty) {
      throw const HelpdeskIdentityMismatchException();
    }
    final session = await sessionStorage.readSession(localOwnerId);
    if (session == null) throw const HelpdeskNotLinkedException();
    final linkedBaseUrl = link['backend_base_url'] as String?;
    if (session.localOwnerId != localOwnerId ||
        session.remoteOwnerId != remoteOwnerId ||
        (linkedBaseUrl != null && linkedBaseUrl != session.baseUrl)) {
      throw const HelpdeskIdentityMismatchException();
    }
    final client = BackendSyncClient.forSession(
      initialSession: session,
      sessionStorage: sessionStorage,
    );
    final profile = await client.getMyProfile();
    if (profile['id'] != remoteOwnerId) {
      throw const HelpdeskIdentityMismatchException();
    }
    return client;
  }

  Future<Map<String, dynamic>> createTicket({
    required String ownerId,
    required String subject,
    required String category,
    required String message,
    required bool includeDiagnostics,
  }) async {
    final client = await clientForOwner(ownerId);
    if (client == null) throw const HelpdeskNotLinkedException();
    return client.createSupportTicket({
      'subject': subject,
      'category': category,
      'message': message,
      'includeSanitizedDiagnostics': includeDiagnostics,
      if (includeDiagnostics)
        'diagnostics': (await diagnosticsService.generateReport(
          ownerId,
        )).toJson(),
    });
  }

  Future<Map<String, dynamic>> listTickets(
    String ownerId, {
    int page = 0,
    String? status,
    String? search,
  }) async {
    final client = await clientForOwner(ownerId);
    if (client == null) throw const HelpdeskNotLinkedException();
    return client.supportTickets(page: page, status: status, search: search);
  }

  Future<Map<String, dynamic>> loadTicket(
    String ownerId,
    String id, {
    bool agentMode = false,
  }) async {
    final client = await clientForOwner(ownerId);
    if (client == null) throw const HelpdeskNotLinkedException();
    return agentMode
        ? client.getAgentSupportTicket(id)
        : client.getSupportTicket(id);
  }

  Future<Map<String, dynamic>> reply(
    String ownerId,
    String id,
    String message,
  ) async {
    final client = await clientForOwner(ownerId);
    if (client == null) throw const HelpdeskNotLinkedException();
    return client.replyToSupportTicket(id, message);
  }

  Future<Map<String, dynamic>> uploadAttachment(
    String ownerId,
    String ticketId,
    String fileName,
    List<int> bytes,
  ) async {
    final client = await clientForOwner(ownerId);
    if (client == null) throw const HelpdeskNotLinkedException();
    return client.uploadSupportAttachment(
      ticketId: ticketId,
      fileName: fileName,
      bytes: bytes,
    );
  }

  Future<List<int>> downloadAttachment(
    String ownerId,
    String ticketId,
    String attachmentId,
  ) async {
    final client = await clientForOwner(ownerId);
    if (client == null) throw const HelpdeskNotLinkedException();
    return client.downloadSupportAttachment(
      ticketId: ticketId,
      attachmentId: attachmentId,
    );
  }

  Future<Map<String, dynamic>> listAgentTickets(
    String ownerId, {
    int page = 0,
    String? status,
    String? priority,
    String? search,
  }) async {
    final client = await clientForOwner(ownerId);
    if (client == null) throw const HelpdeskNotLinkedException();
    return client.agentSupportTickets(
      page: page,
      status: status,
      priority: priority,
      search: search,
    );
  }

  Future<Map<String, dynamic>> agentReply(
    String ownerId,
    String ticketId, {
    required String message,
    required String visibility,
  }) async {
    final client = await clientForOwner(ownerId);
    if (client == null) throw const HelpdeskNotLinkedException();
    return client.agentReplyToSupportTicket(
      ticketId,
      message: message,
      visibility: visibility,
    );
  }

  Future<Map<String, dynamic>> updateAgentTicket(
    String ownerId,
    String ticketId,
    Map<String, dynamic> body,
  ) async {
    final client = await clientForOwner(ownerId);
    if (client == null) throw const HelpdeskNotLinkedException();
    return client.updateAgentSupportTicket(ticketId, body);
  }

  Future<String> remoteOwnerId(String localOwnerId) async {
    final client = await clientForOwner(localOwnerId);
    if (client == null) throw const HelpdeskNotLinkedException();
    final session = await sessionStorage.readSession(localOwnerId);
    if (session == null) throw const HelpdeskNotLinkedException();
    return session.remoteOwnerId;
  }

  Future<Map<String, dynamic>> slaReport(String ownerId) async {
    final client = await clientForOwner(ownerId);
    if (client == null) throw const HelpdeskNotLinkedException();
    return client.supportSlaReport();
  }

  Future<List<Map<String, dynamic>>> supportAgents(String ownerId) async {
    final client = await clientForOwner(ownerId);
    if (client == null) throw const HelpdeskNotLinkedException();
    return client.supportAgents();
  }

  Future<List<Map<String, dynamic>>> supportAssignees(String ownerId) async {
    final client = await clientForOwner(ownerId);
    if (client == null) throw const HelpdeskNotLinkedException();
    return client.supportAssignees();
  }

  Future<List<Map<String, dynamic>>> slaPolicies(String ownerId) async {
    final client = await clientForOwner(ownerId);
    if (client == null) throw const HelpdeskNotLinkedException();
    return client.supportSlaPolicies();
  }

  Future<Map<String, dynamic>> updateSlaPolicy(
    String ownerId,
    String priority,
    Map<String, dynamic> body,
  ) async {
    final client = await clientForOwner(ownerId);
    if (client == null) throw const HelpdeskNotLinkedException();
    return client.updateSupportSlaPolicy(priority, body);
  }

  Future<List<Map<String, dynamic>>> slaEscalationRules(String ownerId) async {
    final client = await clientForOwner(ownerId);
    if (client == null) throw const HelpdeskNotLinkedException();
    return client.supportSlaEscalationRules();
  }

  Future<Map<String, dynamic>> updateSlaEscalationRule(
    String ownerId,
    String priority,
    int level,
    Map<String, dynamic> body,
  ) async {
    final client = await clientForOwner(ownerId);
    if (client == null) throw const HelpdeskNotLinkedException();
    return client.updateSupportSlaEscalationRule(priority, level, body);
  }

  Future<List<Map<String, dynamic>>> slaHolidays(String ownerId) async {
    final client = await clientForOwner(ownerId);
    if (client == null) throw const HelpdeskNotLinkedException();
    return client.supportHolidays();
  }

  Future<void> putSlaHoliday(String ownerId, String date, String name) async {
    final client = await clientForOwner(ownerId);
    if (client == null) throw const HelpdeskNotLinkedException();
    await client.putSupportHoliday(date, name);
  }

  Future<void> deleteSlaHoliday(String ownerId, String date) async {
    final client = await clientForOwner(ownerId);
    if (client == null) throw const HelpdeskNotLinkedException();
    await client.deleteSupportHoliday(date);
  }

  Future<Map<String, dynamic>> upsertAgent(
    String ownerId,
    String remoteUserId,
    Map<String, dynamic> body,
  ) async {
    final client = await clientForOwner(ownerId);
    if (client == null) throw const HelpdeskNotLinkedException();
    return client.upsertSupportAgent(remoteUserId, body);
  }
}
