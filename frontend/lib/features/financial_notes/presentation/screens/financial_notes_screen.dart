import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../authentication/presentation/providers/auth_provider.dart';
import '../../data/models/financial_note.dart';
import '../providers/financial_note_provider.dart';

class FinancialNotesScreen extends ConsumerStatefulWidget {
  const FinancialNotesScreen({super.key});

  @override
  ConsumerState<FinancialNotesScreen> createState() =>
      _FinancialNotesScreenState();
}

class _FinancialNotesScreenState extends ConsumerState<FinancialNotesScreen> {
  String _searchQuery = '';

  bool _isCurrentOwner(String ownerId) =>
      ref.read(authProvider).user?.id == ownerId;

  Future<void> _editNote(String ownerId, {FinancialNote? note}) async {
    final titleController = TextEditingController(text: note?.title ?? '');
    final contentController = TextEditingController(text: note?.content ?? '');
    final formKey = GlobalKey<FormState>();
    var saving = false;
    String? saveError;

    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(note == null ? 'New private note' : 'Edit private note'),
          content: SizedBox(
            width: 520,
            child: Form(
              key: formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextFormField(
                    controller: titleController,
                    autofocus: note == null,
                    maxLength: 160,
                    decoration: const InputDecoration(
                      labelText: 'Title',
                      border: OutlineInputBorder(),
                    ),
                    validator: (value) {
                      final title = value?.trim() ?? '';
                      if (title.isEmpty) return 'Enter a title.';
                      if (title.length > 160) return 'Title is too long.';
                      return null;
                    },
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: contentController,
                    minLines: 5,
                    maxLines: 10,
                    maxLength: 100000,
                    decoration: const InputDecoration(
                      labelText: 'Note',
                      alignLabelWithHint: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                  if (saveError != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      saveError!,
                      style: const TextStyle(color: AppColors.error),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving
                  ? null
                  : () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      if (!formKey.currentState!.validate()) return;
                      setDialogState(() {
                        saving = true;
                        saveError = null;
                      });
                      try {
                        if (!_isCurrentOwner(ownerId)) {
                          throw StateError(
                            'The active user changed. Reopen notes before saving.',
                          );
                        }
                        final repository = ref.read(
                          financialNoteRepositoryProvider,
                        );
                        if (note == null) {
                          await repository.createNote(
                            repository.newNote(
                              ownerId: ownerId,
                              title: titleController.text,
                              content: contentController.text,
                            ),
                          );
                        } else {
                          await repository.updateNote(
                            note.copyWith(
                              title: titleController.text,
                              content: contentController.text,
                            ),
                          );
                        }
                        if (dialogContext.mounted) {
                          Navigator.pop(dialogContext, true);
                        }
                      } catch (error) {
                        setDialogState(() {
                          saving = false;
                          saveError = 'Could not save note: $error';
                        });
                      }
                    },
              child: Text(saving ? 'Saving...' : 'Save'),
            ),
          ],
        ),
      ),
    );
    titleController.dispose();
    contentController.dispose();
    if (saved == true && mounted) {
      ref.invalidate(
        financialNotesProvider(
          FinancialNotesQuery(ownerId, _searchQuery.trim()),
        ),
      );
    }
  }

  Future<void> _deleteNote(String ownerId, FinancialNote note) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete note?'),
        content: Text('Delete "${note.title}" from this device?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.error),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    try {
      if (!_isCurrentOwner(ownerId)) {
        throw StateError(
          'The active user changed. Reopen notes before deleting.',
        );
      }
      await ref
          .read(financialNoteRepositoryProvider)
          .deleteNote(note.id, ownerId);
      if (!mounted) return;
      ref.invalidate(
        financialNotesProvider(
          FinancialNotesQuery(ownerId, _searchQuery.trim()),
        ),
      );
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Note deleted.')));
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not delete note: $error'),
          backgroundColor: AppColors.error,
        ),
      );
    }
  }

  Future<void> _exportNotes(String ownerId) async {
    try {
      if (!_isCurrentOwner(ownerId)) {
        throw StateError(
          'The active user changed. Reopen notes before exporting.',
        );
      }
      final notes = await ref
          .read(financialNoteRepositoryProvider)
          .getNotes(ownerId);
      if (!_isCurrentOwner(ownerId)) {
        throw StateError(
          'The active user changed. Reopen notes before exporting.',
        );
      }
      final content = const JsonEncoder.withIndent('  ').convert({
        'format': 'personal-finance-notes',
        'version': 1,
        'exportedAt': DateTime.now().toIso8601String(),
        'notes': notes.map((note) => note.toMap()).toList(),
      });
      final fileName =
          'financial_notes_${DateFormat('yyyyMMdd_HHmmss').format(DateTime.now())}.json';
      if (!_isCurrentOwner(ownerId)) {
        throw StateError(
          'The active user changed. Reopen notes before exporting.',
        );
      }
      final result = await FilePicker.saveFile(
        dialogTitle: 'Export private notes',
        fileName: fileName,
        bytes: Uint8List.fromList(utf8.encode(content)),
        type: FileType.custom,
        allowedExtensions: const ['json'],
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            kIsWeb
                ? 'Notes download started.'
                : result == null
                ? 'Notes export cancelled.'
                : 'Notes exported.',
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not export notes: $error'),
          backgroundColor: AppColors.error,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final ownerId = ref.watch(authProvider).user?.id;
    if (ownerId == null || ownerId.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('Financial Notes')),
        body: const Center(child: Text('Sign in to access private notes.')),
      );
    }

    final query = FinancialNotesQuery(ownerId, _searchQuery.trim());
    final notes = ref.watch(financialNotesProvider(query));
    return Scaffold(
      appBar: AppBar(
        title: const Text('Financial Notes'),
        actions: [
          IconButton(
            tooltip: 'Export notes',
            onPressed: () => _exportNotes(ownerId),
            icon: const Icon(Icons.file_download_outlined),
          ),
          IconButton(
            tooltip: 'Add note',
            onPressed: () => _editNote(ownerId),
            icon: const Icon(Icons.add),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: TextField(
              onChanged: (value) => setState(() => _searchQuery = value),
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _searchQuery.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Clear search',
                        onPressed: () => setState(() => _searchQuery = ''),
                        icon: const Icon(Icons.clear),
                      ),
                hintText: 'Search your notes',
                border: const OutlineInputBorder(),
              ),
            ),
          ),
          Expanded(
            child: notes.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (error, _) =>
                  Center(child: Text('Could not load notes: $error')),
              data: (items) => items.isEmpty
                  ? Center(
                      child: Text(
                        _searchQuery.isEmpty
                            ? 'No private notes yet.'
                            : 'No notes match your search.',
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                      itemCount: items.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        final note = items[index];
                        return Card(
                          child: ListTile(
                            leading: const Icon(
                              Icons.sticky_note_2_outlined,
                              color: AppColors.primary,
                            ),
                            title: Text(
                              note.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              note.content.isEmpty
                                  ? 'Updated ${DateFormat.yMMMd().format(note.updatedAt)}'
                                  : '${note.content}\nUpdated ${DateFormat.yMMMd().format(note.updatedAt)}',
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                            ),
                            isThreeLine: note.content.isNotEmpty,
                            trailing: IconButton(
                              tooltip: 'Delete note',
                              onPressed: () => _deleteNote(ownerId, note),
                              icon: const Icon(
                                Icons.delete_outline,
                                color: AppColors.error,
                              ),
                            ),
                            onTap: () => _editNote(ownerId, note: note),
                          ),
                        );
                      },
                    ),
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _editNote(ownerId),
        tooltip: 'Add note',
        child: const Icon(Icons.add),
      ),
    );
  }
}
