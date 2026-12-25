import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../data/models/financial_note.dart';
import '../../data/repositories/financial_note_repository.dart';
import '../../../../shared/providers/database_provider.dart';

class FinancialNotesQuery {
  final String ownerId;
  final String query;

  const FinancialNotesQuery(this.ownerId, this.query);

  @override
  bool operator ==(Object other) =>
      other is FinancialNotesQuery &&
      other.ownerId == ownerId &&
      other.query == query;

  @override
  int get hashCode => Object.hash(ownerId, query);
}

final financialNoteRepositoryProvider = Provider<FinancialNoteRepository>(
  (ref) => FinancialNoteRepository(ref.watch(appDatabaseProvider)),
);

final financialNotesProvider =
    FutureProvider.family<List<FinancialNote>, FinancialNotesQuery>((
      ref,
      query,
    ) {
      return ref
          .watch(financialNoteRepositoryProvider)
          .getNotes(query.ownerId, query: query.query);
    });
