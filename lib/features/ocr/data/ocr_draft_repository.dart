import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/database/providers/database_providers.dart';

const discardedOcrDraftStatus = 'discarded';

class OcrDraftMissingException implements Exception {
  const OcrDraftMissingException();
}

class OcrDraftUnavailableError extends StateError {
  OcrDraftUnavailableError() : super('This receipt draft is no longer active');
}

// Older schemas have no column for a partially typed amount. Keep the text
// alongside the existing error in a versioned envelope that backups preserve.
class OcrReviewMetadata {
  const OcrReviewMetadata({this.amountText, this.errorMessage});

  final String? amountText;
  final String? errorMessage;
  static const _prefix = '__ocr_review_v1__:';

  String? encode() {
    if (amountText == null) return errorMessage;
    return '$_prefix${jsonEncode({'amountText': amountText, 'errorMessage': errorMessage})}';
  }

  static OcrReviewMetadata decode(String? value) {
    if (value == null || !value.startsWith(_prefix)) {
      return OcrReviewMetadata(errorMessage: value);
    }
    try {
      final data = jsonDecode(value.substring(_prefix.length));
      if (data is Map<String, dynamic> &&
          data['amountText'] is String &&
          (data['errorMessage'] == null || data['errorMessage'] is String)) {
        return OcrReviewMetadata(
          amountText: data['amountText'] as String,
          errorMessage: data['errorMessage'] as String?,
        );
      }
    } catch (_) {
      // Treat malformed/older contents as a regular message.
    }
    return OcrReviewMetadata(errorMessage: value);
  }
}

class OcrDraftRepository {
  OcrDraftRepository(this._database);

  final AppDatabase _database;

  Future<String> createDraft({
    required String status,
    String? imagePath,
    String? rawText,
    double? confidence,
    String? storeName,
    int? amount,
    String? categoryGuess,
    String? errorMessage,
  }) async {
    final now = DateTime.now();
    final id = 'ocr_${now.microsecondsSinceEpoch}';

    await _database.into(_database.ocrDrafts).insert(
          OcrDraftsCompanion.insert(
            localId: id,
            ocrStatus: status,
            sourceImagePath: Value(imagePath),
            ocrRawText: Value(rawText),
            ocrConfidence: Value(confidence),
            parsedStoreName: Value(storeName),
            parsedTotalAmount: Value(amount),
            parsedTransactionDate: const Value(null),
            parsedCategoryGuess: Value(categoryGuess),
            errorMessage: Value(errorMessage),
            createdAt: now,
            lastModifiedAt: now,
          ),
        );

    return id;
  }

  Future<void> updateDraft({
    required String localId,
    required String status,
    String? imagePath,
    String? rawText,
    double? confidence,
    String? storeName,
    int? amount,
    String? categoryGuess,
    String? errorMessage,
  }) async {
    final updated = await (_database.update(_database.ocrDrafts)
          ..where((tbl) => tbl.localId.equals(localId) &
              tbl.ocrStatus.equals(discardedOcrDraftStatus).not()))
        .write(
      OcrDraftsCompanion(
        ocrStatus: Value(status),
        sourceImagePath: Value(imagePath),
        ocrRawText: Value(rawText),
        ocrConfidence: Value(confidence),
        parsedStoreName: Value(storeName),
        parsedTotalAmount: Value(amount),
        parsedCategoryGuess: Value(categoryGuess),
        errorMessage: Value(errorMessage),
        lastModifiedAt: Value(DateTime.now()),
      ),
    );
    if (updated != 1) throw const OcrDraftMissingException();
  }

  Future<void> consumeDraft(String localId) async {
    final claimed = await (_database.update(_database.ocrDrafts)
          ..where((draft) => draft.localId.equals(localId) &
              draft.ocrStatus.equals(discardedOcrDraftStatus).not()))
        .write(OcrDraftsCompanion(
          ocrStatus: const Value(discardedOcrDraftStatus),
          sourceImagePath: const Value(null),
          lastModifiedAt: Value(DateTime.now()),
        ));
    if (claimed != 1) throw OcrDraftUnavailableError();
  }

  Stream<OcrDraft?> watchLatestDraft() {
    return (_database.select(_database.ocrDrafts)
          ..orderBy([(t) => OrderingTerm.desc(t.createdAt)])
          ..limit(1))
        .watchSingleOrNull();
  }
}

final ocrDraftRepositoryProvider = Provider<OcrDraftRepository>((ref) {
  final database = ref.watch(appDatabaseProvider);
  return OcrDraftRepository(database);
});
