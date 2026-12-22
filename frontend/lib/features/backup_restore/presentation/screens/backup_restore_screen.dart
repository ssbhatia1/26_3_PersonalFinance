import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../settings/presentation/providers/settings_provider.dart';

class BackupRestoreScreen extends ConsumerStatefulWidget {
  const BackupRestoreScreen({super.key});

  @override
  ConsumerState<BackupRestoreScreen> createState() => _BackupRestoreScreenState();
}

class _BackupRestoreScreenState extends ConsumerState<BackupRestoreScreen> {
  bool _busy = false;

  Future<void> _export() async {
    setState(() => _busy = true);
    try {
      final path = await ref.read(settingsProvider.notifier).exportFullBackupToFile();
      if (mounted) _message(path == null ? 'Backup cancelled' : 'Backup saved to $path');
    } catch (error) { if (mounted) _message('Backup failed: $error'); }
    finally { if (mounted) setState(() => _busy = false); }
  }

  Future<void> _restore() async {
    final result = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: ['json']);
    if (result.isEmpty || !mounted) return;
    final content = utf8.decode(await result.first.readAsBytes());
    final proceed = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('Restore local backup?'),
      content: Text('Restore ${result.first.name}? Existing matching records may be updated.'),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Restore'))],
    ));
    if (proceed != true) return;
    setState(() => _busy = true);
    try {
      final counts = await ref.read(settingsProvider.notifier).importBackupJson(content);
      if (mounted) _message('Restored ${counts['accounts']} accounts and ${counts['transactions']} transactions');
    } catch (error) { if (mounted) _message('Restore failed: $error'); }
    finally { if (mounted) setState(() => _busy = false); }
  }

  void _message(String message) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Backup & Restore')),
    body: Padding(
      padding: const EdgeInsets.all(20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Icon(Icons.security_outlined, size: 56),
        const SizedBox(height: 12),
        const Text('Your backup remains on your device until you choose where to save it.', textAlign: TextAlign.center),
        const SizedBox(height: 24),
        FilledButton.icon(onPressed: _busy ? null : _export, icon: const Icon(Icons.download_outlined), label: const Text('Create backup file')),
        const SizedBox(height: 12),
        OutlinedButton.icon(onPressed: _busy ? null : _restore, icon: const Icon(Icons.upload_file_outlined), label: const Text('Restore from backup')),
        if (_busy) const Padding(padding: EdgeInsets.only(top: 24), child: Center(child: CircularProgressIndicator())),
      ]),
    ),
  );
}
