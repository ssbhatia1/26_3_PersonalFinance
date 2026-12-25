import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../settings/presentation/providers/settings_provider.dart';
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
