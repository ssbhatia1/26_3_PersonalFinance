import 'package:personal_finance/features/authentication/data/session_token_storage.dart';

class MemorySessionTokenStorage implements SessionTokenStorage {
  String? _token;

  @override
  Future<String?> read() async => _token;

  @override
  Future<void> write(String token) async {
    _token = token;
  }

  @override
  Future<void> delete() async {
    _token = null;
  }
}
