import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../authentication/presentation/providers/auth_provider.dart';
import '../../../settings/presentation/providers/settings_provider.dart';
import '../../../../shared/providers/database_provider.dart';
import '../../data/repositories/cloud_backup_repository.dart';
import '../../data/services/encrypted_backup_service.dart';

class BackupRestoreScreen extends ConsumerStatefulWidget {
  const BackupRestoreScreen({super.key});

  @override
  ConsumerState<BackupRestoreScreen> createState() =>
      _BackupRestoreScreenState();
}

class _BackupRestoreScreenState extends ConsumerState<BackupRestoreScreen> {
  bool _busy = false;

  Future<String?> _askPassphrase({required bool confirm}) async {
    final password = TextEditingController();
    final confirmation = TextEditingController();
    String? errorText;
    final result = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: Text(confirm ? 'Protect your backup' : 'Unlock backup'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: password,
                obscureText: true,
                autofocus: true,
                autofillHints: confirm
                    ? const [AutofillHints.newPassword]
                    : const [AutofillHints.password],
                decoration: const InputDecoration(
                  labelText: 'Backup passphrase',
                  border: OutlineInputBorder(),
                ),
              ),
              if (confirm) ...[
                const SizedBox(height: 12),
                TextField(
                  controller: confirmation,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Confirm passphrase',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
              if (errorText != null) ...[
                const SizedBox(height: 8),
                Text(errorText!, style: TextStyle(color: Theme.of(dialogContext).colorScheme.error)),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                final value = password.text;
                if (confirm &&
                    value.length <
                        EncryptedBackupService.minimumPassphraseLength) {
                  setDialogState(
                    () => errorText = 'Use at least 12 characters.',
                  );
                  return;
                }
                if (!confirm && value.isEmpty) {
                  setDialogState(
                    () => errorText = 'Enter the backup passphrase.',
                  );
                  return;
                }
                if (confirm && value != confirmation.text) {
                  setDialogState(() => errorText = 'Passphrases do not match.');
                  return;
                }
                Navigator.pop(dialogContext, value);
              },
              child: Text(confirm ? 'Encrypt backup' : 'Continue'),
            ),
          ],
        ),
      ),
    );
    password.clear();
    confirmation.clear();
    password.dispose();
    confirmation.dispose();
    return result;
  }

  Future<void> _export() async {
    final passphrase = await _askPassphrase(confirm: true);
    if (passphrase == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final path = await ref
          .read(settingsProvider.notifier)
          .exportEncryptedBackupToFile(passphrase);
      if (mounted) {
        _message(path == null ? 'Backup save cancelled' : 'Encrypted backup saved to $path');
      }
    } catch (error) {
      if (mounted) _message('Encrypted backup failed: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _confirmRestore(String fileName, {required bool plaintext}) async {
    return await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: Text(plaintext ? 'Restore plaintext legacy backup?' : 'Restore encrypted backup?'),
            content: Text(
              plaintext
                  ? '$fileName is an unencrypted JSON backup. Its SHA-256 checksum can detect accidental corruption but does not prove who created it. Restore only if you trust this file. Existing matching records may be updated.'
                  : 'Restore $fileName? Existing matching records may be updated. The encrypted envelope and backup contents will be validated before the database import.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const Text('Restore'),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<void> _restore() async {
    final result = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['pfbackup', 'json'],
    );
    if (result.isEmpty || !mounted) return;

    final picked = result.first;
    final String content;
    try {
      content = utf8.decode(await picked.readAsBytes());
    } on Object catch (error) {
      if (mounted) _message('Backup file could not be read: $error');
      return;
    }
    final encrypted = const EncryptedBackupService().isEncryptedEnvelope(
      content,
    );
    final passphrase = encrypted
        ? await _askPassphrase(confirm: false)
        : null;
    if (encrypted && passphrase == null) return;
    if (!mounted) return;

    final proceed = await _confirmRestore(picked.name, plaintext: !encrypted);
    if (!proceed || !mounted) return;

    setState(() => _busy = true);
    try {
      final notifier = ref.read(settingsProvider.notifier);
      final counts = encrypted
          ? await notifier.importEncryptedBackup(content, passphrase!)
          : await notifier.importBackupJson(content);
      if (mounted) {
        _message(
          'Restored ${counts['accounts']} accounts and ${counts['transactions']} transactions.',
        );
      }
    } catch (error) {
      if (mounted) _message('Restore failed: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _message(String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Backup & Restore')),
    body: Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Icon(Icons.security_outlined, size: 56),
          const SizedBox(height: 12),
          const Text(
            'New backups are encrypted on this device before you choose where to save them. Keep your passphrase safe; it is not stored with the backup.',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: _busy ? null : _export,
            icon: const Icon(Icons.lock_outline),
            label: const Text('Create encrypted backup'),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _busy ? null : _restore,
            icon: const Icon(Icons.upload_file_outlined),
            label: const Text('Restore encrypted or legacy backup'),
          ),
          const SizedBox(height: 20),
          _CloudBackupStatusCard(
            busy: _busy,
            onQueueCloudBackup: () async {
              final ownerId = ref.read(authProvider).user?.id;
              if (ownerId == null) {
                _message('Sign in to create an encrypted cloud backup snapshot.');
                return;
              }
              final passphrase = await _askPassphrase(confirm: true);
              if (passphrase == null || !mounted) return;
              setState(() => _busy = true);
              try {
                final res = await ref
                    .read(cloudBackupRepositoryProvider)
                    .createAndUploadEncryptedBackup(
                      ownerId: ownerId,
                      passphrase: passphrase,
                    );
                if (mounted) {
                  _message(
                    res.record.uploadStatus == 'uploaded'
                        ? 'Encrypted backup uploaded to cloud storage.'
                        : 'Encrypted v2 envelope created locally (cloud upload ${res.record.uploadStatus}).',
                  );
                }
              } catch (e) {
                if (mounted) _message('Cloud backup failed: $e');
              } finally {
                if (mounted) setState(() => _busy = false);
              }
            },
          ),
          if (_busy)
            const Padding(
              padding: EdgeInsets.only(top: 24),
              child: Center(child: CircularProgressIndicator()),
            ),
        ],
      ),
    ),
  );
}

class _CloudBackupStatusCard extends ConsumerWidget {
  final bool busy;
  final VoidCallback onQueueCloudBackup;

  const _CloudBackupStatusCard({
    required this.busy,
    required this.onQueueCloudBackup,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repo = ref.watch(cloudBackupRepositoryProvider);
    final ownerId = ref.watch(authProvider.select((s) => s.user?.id));
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  repo.isCloudConfigured
                      ? Icons.cloud_done_outlined
                      : Icons.cloud_off_outlined,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    repo.isCloudConfigured
                        ? 'Cloud Backup Provider: ${repo.cloudProviderName}'
                        : 'Cloud Backup Upload: BLOCKED (no cloud storage configured)',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            const Text(
              'Uses AES-256-GCM envelope encryption (random 256-bit DEK wrapped by '
              'PBKDF2-HMAC-SHA256 KEK). Plaintext data is never uploaded, and '
              'forgotten passphrases cannot be recovered by the server.',
              style: TextStyle(fontSize: 12),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: busy || ownerId == null ? null : onQueueCloudBackup,
              icon: const Icon(Icons.cloud_upload_outlined),
              label: const Text('Create & Test Cloud Backup Envelope (v2)'),
            ),
            if (ownerId != null)
              FutureBuilder<List<CloudBackupRecord>>(
                future: repo.listRecords(ownerId),
                builder: (context, snap) {
                  final items = snap.data ?? const <CloudBackupRecord>[];
                  if (items.isEmpty) return const SizedBox.shrink();
                  return Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Recent Envelope Backups (${items.length}):',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        for (final r in items.take(3))
                          Text(
                            '• v${r.formatVersion} • ${r.byteSize} B • ${r.uploadStatus}',
                            style: const TextStyle(fontSize: 11),
                          ),
                      ],
                    ),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }
}
