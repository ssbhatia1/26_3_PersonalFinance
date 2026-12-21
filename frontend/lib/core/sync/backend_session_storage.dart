import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:uuid/uuid.dart';

class BackendSyncSession {
  final String localOwnerId;
  final String remoteOwnerId;
  final String remoteEmail;
  final String remoteFullName;
  final String deviceId;
  final String baseUrl;
  final String accessToken;
  final String refreshToken;
  final DateTime? accessTokenExpiresAt;

  const BackendSyncSession({
    required this.localOwnerId,
    required this.remoteOwnerId,
    required this.remoteEmail,
    required this.remoteFullName,
    required this.deviceId,
    required this.baseUrl,
    required this.accessToken,
    required this.refreshToken,
    this.accessTokenExpiresAt,
  });

  bool get isAccessTokenExpired {
    if (accessTokenExpiresAt == null) return false;
    return DateTime.now().toUtc().isAfter(
          accessTokenExpiresAt!.subtract(const Duration(seconds: 30)),
        );
  }

  BackendSyncSession copyWith({
    String? accessToken,
    String? refreshToken,
    DateTime? accessTokenExpiresAt,
    String? baseUrl,
  }) {
    return BackendSyncSession(
      localOwnerId: localOwnerId,
      remoteOwnerId: remoteOwnerId,
      remoteEmail: remoteEmail,
      remoteFullName: remoteFullName,
      deviceId: deviceId,
      baseUrl: baseUrl ?? this.baseUrl,
      accessToken: accessToken ?? this.accessToken,
      refreshToken: refreshToken ?? this.refreshToken,
      accessTokenExpiresAt: accessTokenExpiresAt ?? this.accessTokenExpiresAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'localOwnerId': localOwnerId,
        'remoteOwnerId': remoteOwnerId,
        'remoteEmail': remoteEmail,
        'remoteFullName': remoteFullName,
        'deviceId': deviceId,
        'baseUrl': baseUrl,
        'accessToken': accessToken,
        'refreshToken': refreshToken,
        'accessTokenExpiresAt': accessTokenExpiresAt?.toUtc().toIso8601String(),
      };

  factory BackendSyncSession.fromJson(Map<String, dynamic> json) {
    final expiresRaw = json['accessTokenExpiresAt'] as String?;
    return BackendSyncSession(
      localOwnerId: json['localOwnerId'] as String,
      remoteOwnerId: json['remoteOwnerId'] as String,
      remoteEmail: (json['remoteEmail'] as String?) ?? '',
      remoteFullName: (json['remoteFullName'] as String?) ?? '',
      deviceId: json['deviceId'] as String,
      baseUrl: json['baseUrl'] as String,
      accessToken: json['accessToken'] as String,
      refreshToken: json['refreshToken'] as String,
      accessTokenExpiresAt:
          expiresRaw == null ? null : DateTime.tryParse(expiresRaw)?.toUtc(),
    );
  }
}

abstract interface class BackendSessionStorage {
  Future<BackendSyncSession?> readSession(String localOwnerId);
  Future<void> writeSession(BackendSyncSession session);
  Future<void> deleteSession(String localOwnerId);
  Future<String> getOrCreateDeviceId(String localOwnerId);
}

class SecureBackendSessionStorage implements BackendSessionStorage {
  static const _sessionPrefix = 'pf_sync_session_v1_';
  static const _devicePrefix = 'pf_sync_device_v1_';
  static const _uuid = Uuid();
  final FlutterSecureStorage _storage;

  const SecureBackendSessionStorage({
    FlutterSecureStorage storage = const FlutterSecureStorage(),
  }) : _storage = storage;

  @override
  Future<BackendSyncSession?> readSession(String localOwnerId) async {
    final raw = await _storage.read(key: '$_sessionPrefix$localOwnerId');
    if (raw == null || raw.isEmpty) return null;
    try {
      return BackendSyncSession.fromJson(
        Map<String, dynamic>.from(jsonDecode(raw) as Map),
      );
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> writeSession(BackendSyncSession session) async {
    await _storage.write(
      key: '$_sessionPrefix${session.localOwnerId}',
      value: jsonEncode(session.toJson()),
    );
  }

  @override
  Future<void> deleteSession(String localOwnerId) async {
    await _storage.delete(key: '$_sessionPrefix$localOwnerId');
  }

  @override
  Future<String> getOrCreateDeviceId(String localOwnerId) async {
    final key = '$_devicePrefix$localOwnerId';
    final existing = await _storage.read(key: key);
    if (existing != null && existing.isNotEmpty) return existing;
    final generated = 'dev_${_uuid.v4()}';
    await _storage.write(key: key, value: generated);
    return generated;
  }

  static String currentPlatform() {
    if (kIsWeb) return 'web';
    if (Platform.isAndroid) return 'android';
    if (Platform.isIOS) return 'ios';
    if (Platform.isWindows) return 'windows';
    if (Platform.isMacOS) return 'macos';
    if (Platform.isLinux) return 'linux';
    return 'other';
  }
}

class InMemoryBackendSessionStorage implements BackendSessionStorage {
  final Map<String, BackendSyncSession> _sessions = {};
  final Map<String, String> _deviceIds = {};
  static const _uuid = Uuid();

  @override
  Future<BackendSyncSession?> readSession(String localOwnerId) async =>
      _sessions[localOwnerId];

  @override
  Future<void> writeSession(BackendSyncSession session) async {
    _sessions[session.localOwnerId] = session;
  }

  @override
  Future<void> deleteSession(String localOwnerId) async {
    _sessions.remove(localOwnerId);
  }

  @override
  Future<String> getOrCreateDeviceId(String localOwnerId) async {
    return _deviceIds.putIfAbsent(localOwnerId, () => 'dev_${_uuid.v4()}');
  }
}
