import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_wallet_app/core/database/app_database.dart';
import 'package:smart_wallet_app/features/ocr/data/ocr_draft_repository.dart';
import 'package:smart_wallet_app/features/transactions/application/quick_entry_form_provider.dart';
import 'package:smart_wallet_app/features/transactions/data/transaction_repository.dart';

import '../../test_support/sqlite_test_setup.dart';

void main() {
  late AppDatabase database;
  late TransactionRepository repository;

  setUpAll(() {
    configureSqliteForTests();
  });

  setUp(() {
    database = AppDatabase.forTesting(NativeDatabase.memory());
    repository = TransactionRepository(database);
  });

  tearDown(() async {
    await database.close();
  });

  test('createFromQuickEntry stores an expense transaction', () async {
    await repository.createFromQuickEntry(
      QuickEntryFormState(
        type: TransactionEntryType.expense,
        amount: '12000',
        accountId: 'cash',
        categoryId: 'expense-food',
        memo: 'lunch',
        occurredAt: DateTime(2026, 5, 4, 12, 30),
      ),
    );

    final rows = await database.select(database.transactions).get();
    expect(rows, hasLength(1));
    expect(rows.single.type, 'expense');
    expect(rows.single.amount, 12000);
    expect(rows.single.accountId, 'cash');
    expect(rows.single.categoryId, 'expense-food');
    expect(rows.single.fromAccountId, isNull);
    expect(rows.single.toAccountId, isNull);
    expect(rows.single.memo, 'lunch');
  });

  test('only one concurrent save can use the same receipt draft', () async {
    final receipts = OcrDraftRepository(database);
    final draftId = await receipts.createDraft(status: 'reviewRequired');
    final form = QuickEntryFormState(
      amount: '8900',
      accountId: 'cash',
      ocrDraftId: draftId,
    );
    final results = await Future.wait([
      for (var i = 0; i < 2; i++)
        repository.createFromQuickEntry(form).then<Object?>((_) => null,
            onError: (Object error) => error),
    ]);

    expect(results.whereType<StateError>(), hasLength(1));
    expect((await database.select(database.transactions).get()).single.amount,
        8900);
    expect((await receipts.watchLatestDraft().first)?.ocrStatus, 'discarded');
    await expectLater(
      receipts.updateDraft(localId: draftId, status: 'reviewRequired'),
      throwsA(isA<OcrDraftMissingException>()),
    );
  });

  test('a failed transaction insert leaves the receipt open for retry', () async {
    final receipts = OcrDraftRepository(database);
    final draftId = await receipts.createDraft(status: 'reviewRequired');
    final form = QuickEntryFormState(
      amount: '8900',
      accountId: 'cash',
      ocrDraftId: draftId,
    );
    await database.customStatement('''
      CREATE TRIGGER reject_test_insert BEFORE INSERT ON transactions
      BEGIN SELECT RAISE(ABORT, 'Test write failure'); END;
    ''');

    await expectLater(repository.createFromQuickEntry(form), throwsException);
    expect((await receipts.watchLatestDraft().first)?.ocrStatus,
        'reviewRequired');
    expect(await database.select(database.transactions).get(), isEmpty);

    await database.customStatement('DROP TRIGGER reject_test_insert');
    await repository.createFromQuickEntry(form);
    expect((await database.select(database.transactions).get()).single.amount,
        8900);
  });

  test('createFromQuickEntry rejects transfer between the same account', () async {
    await expectLater(
      repository.createFromQuickEntry(
        const QuickEntryFormState(
          type: TransactionEntryType.transfer,
          amount: '5000',
          fromAccountId: 'cash',
          toAccountId: 'cash',
        ),
      ),
      throwsArgumentError,
    );

    final rows = await database.select(database.transactions).get();
    expect(rows, isEmpty);
  });

  test('updateFromQuickEntry converts transfer into expense and clears transfer fields',
      () async {
    await repository.createFromQuickEntry(
      QuickEntryFormState(
        type: TransactionEntryType.transfer,
        amount: '30000',
        fromAccountId: 'bank',
        toAccountId: 'cash',
        memo: 'withdraw',
        occurredAt: DateTime(2026, 5, 4, 9),
      ),
    );
    final original = await database.select(database.transactions).getSingle();

    await repository.updateFromQuickEntry(
      QuickEntryFormState(
        type: TransactionEntryType.expense,
        amount: '18000',
        accountId: 'card',
        categoryId: 'expense-shopping',
        memo: 'supplies',
        occurredAt: DateTime(2026, 5, 4, 10),
        editingId: original.localId,
      ),
    );

    final updated = await database.select(database.transactions).getSingle();
    expect(updated.type, 'expense');
    expect(updated.amount, 18000);
    expect(updated.accountId, 'card');
    expect(updated.categoryId, 'expense-shopping');
    expect(updated.fromAccountId, isNull);
    expect(updated.toAccountId, isNull);
    expect(updated.memo, 'supplies');
  });

  test('softDeleteTransaction hides a transaction without removing the row', () async {
    await repository.createFromQuickEntry(
      QuickEntryFormState(
        type: TransactionEntryType.income,
        amount: '90000',
        accountId: 'bank',
        categoryId: 'income-salary',
        occurredAt: DateTime(2026, 5, 4, 8),
      ),
    );
    final original = await database.select(database.transactions).getSingle();

    await repository.softDeleteTransaction(original.localId);

    final deleted = await database.select(database.transactions).getSingle();
    expect(deleted.deletedAt, isNotNull);
    expect(deleted.lastModifiedAt.isAfter(original.lastModifiedAt), isTrue);
  });

  test('editing a missing transaction reports failure', () async {
    await expectLater(
      repository.updateFromQuickEntry(const QuickEntryFormState(
        type: TransactionEntryType.expense,
        amount: '9000',
        accountId: 'cash',
        editingId: 'missing',
      )),
      throwsStateError,
    );
    expect(await database.select(database.transactions).get(), isEmpty);
  });

  test('editing a deleted transaction reports failure without changing it', () async {
    await repository.createFromQuickEntry(const QuickEntryFormState(
      type: TransactionEntryType.expense,
      amount: '5000',
      accountId: 'cash',
    ));
    final original = await database.select(database.transactions).getSingle();
    await repository.softDeleteTransaction(original.localId);

    await expectLater(
      repository.updateFromQuickEntry(QuickEntryFormState(
        type: TransactionEntryType.expense,
        amount: '9000',
        accountId: 'cash',
        editingId: original.localId,
      )),
      throwsStateError,
    );
    final deleted = await database.select(database.transactions).getSingle();
    expect(deleted.deletedAt, isNotNull);
    expect(deleted.amount, 5000);
  });
}
