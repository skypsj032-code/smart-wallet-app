import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/theme/app_colors.dart';
import '../../../core/constants/app_spacing.dart';
import '../../../core/platform/ocr_platform_support.dart';
import '../../../shared/widgets/app_scaffold.dart';
import '../../../shared/widgets/glass_card.dart';
import '../../../shared/widgets/transaction_amount_field.dart';
import '../../transactions/application/quick_entry_exit_coordinator.dart';
import '../../transactions/application/quick_entry_form_provider.dart';
import '../../transactions/application/quick_entry_options_provider.dart';
import '../application/ocr_capture_provider.dart';

class OcrReviewScreen extends ConsumerStatefulWidget {
  const OcrReviewScreen({super.key});

  @override
  ConsumerState<OcrReviewScreen> createState() => _OcrReviewScreenState();
}

class _OcrReviewScreenState extends ConsumerState<OcrReviewScreen> {
  late final TextEditingController _rawTextController;
  late final TextEditingController _storeNameController;
  late final TextEditingController _amountController;
  late final TextEditingController _categoryController;

  bool _hasUnsavedChanges = false;
  bool _isContinuing = false;
  String? _lastHydratedKey;
  OcrDraftState? _reviewBaseline;
  QuickEntryFormState? _returnedEntry;
  (String?, bool)? _returnedReceipt;
  ({String amount, String memo, String? categoryId})? _returnedPrefill;

  @override
  void initState() {
    super.initState();
    _rawTextController = TextEditingController();
    _storeNameController = TextEditingController();
    _amountController = TextEditingController();
    _categoryController = TextEditingController();
  }

  @override
  void dispose() {
    _rawTextController.dispose();
    _storeNameController.dispose();
    _amountController.dispose();
    _categoryController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!isOcrPlatformSupported) {
      return AppScaffold(
        title: '영수증 검토',
        body: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.all(AppSpacing.lg),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.04),
                  borderRadius: BorderRadius.circular(24),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.receipt_long_outlined, size: 32),
                    const SizedBox(height: AppSpacing.md),
                    Text(
                      '이 기기에서는 영수증 검토를 사용할 수 없어요',
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    const Text(
                      '영수증 스캔은 Android, iOS에서만 지원됩니다. 데스크탑에서는 빠른 입력으로 직접 기록할 수 있어요.',
                    ),
                  ],
                ),
              ),
              const Spacer(),
              FilledButton.icon(
                onPressed: () => context.push('/quick-entry'),
                icon: const Icon(Icons.keyboard_alt_outlined),
                label: const Text('빠른 입력 열기'),
              ),
            ],
          ),
        ),
      );
    }

    final draft = ref.watch(ocrCaptureProvider);
    if (draft.isRestoring) {
      return const AppScaffold(
        title: '영수증 검토',
        body: Center(child: CircularProgressIndicator()),
      );
    }
    final isBusy = _isContinuing ||
        draft.status == OcrFlowStatus.capturing ||
        draft.status == OcrFlowStatus.parsed;

    _syncControllersIfNeeded(draft);

    final parsedAmount = _sanitizeAmount(_amountController.text);
    final needsManualEntry = draft.status == OcrFlowStatus.failed ||
        (_storeNameController.text.trim().isEmpty &&
            _rawTextController.text.trim().isEmpty);
    final hasVisibleDraft = draft.hasImage ||
        draft.hasRawText ||
        draft.hasParsedStoreName ||
        draft.hasParsedAmount ||
        _rawTextController.text.trim().isNotEmpty ||
        _storeNameController.text.trim().isNotEmpty ||
        _amountController.text.trim().isNotEmpty;

    if (!hasVisibleDraft && draft.status == OcrFlowStatus.idle) {
      return AppScaffold(
        title: '영수증 검토',
        body: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const _EmptyReviewState(),
              const Spacer(),
              FilledButton.icon(
                onPressed: _openCamera,
                icon: const Icon(Icons.camera_alt_outlined),
                label: const Text('영수증 촬영하기'),
              ),
              const SizedBox(height: AppSpacing.sm),
              OutlinedButton.icon(
                onPressed: _isContinuing
                    ? null
                    : () => _continueToQuickEntry(includeReview: false),
                icon: const Icon(Icons.keyboard_alt_outlined),
                label: const Text('직접 입력하기'),
              ),
            ],
          ),
        ),
      );
    }

    return AppScaffold(
      title: '영수증 검토',
      body: Column(
        children: [
          Expanded(
            child: ListView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              children: [
                if (draft.errorMessage case final message?) ...[
                  _InlineError(
                      message: switch (message) {
                    'Enter a valid amount before continuing.' =>
                      '결제 금액을 확인해 주세요.',
                    'Provide either a merchant name or some OCR text to review.' =>
                      '상호를 적거나 직접 입력해 주세요.',
                    _ => message,
                  }),
                  const SizedBox(height: AppSpacing.sm),
                ],
                GlassCard(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Column(
                    children: [
                      TransactionAmountField(
                        controller: _amountController,
                        readOnly: isBusy,
                        onChanged: (_) => _markDirty(),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      TextField(
                        controller: _storeNameController,
                        enabled: !isBusy,
                        textInputAction: TextInputAction.next,
                        decoration: const InputDecoration(labelText: '상호'),
                        onChanged: (_) => _markDirty(),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      TextField(
                        controller: _categoryController,
                        enabled: !isBusy,
                        textInputAction: TextInputAction.done,
                        decoration: const InputDecoration(labelText: '예상 카테고리'),
                        onChanged: (_) => _markDirty(),
                      ),
                      if (_hasUnsavedChanges)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton.icon(
                            onPressed: isBusy ? null : _restoreReviewBaseline,
                            icon: const Icon(Icons.undo_outlined),
                            label: const Text('수정 되돌리기'),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                if (needsManualEntry)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      onPressed: isBusy
                          ? null
                          : () => _continueToQuickEntry(includeReview: true),
                      child: const Text('직접 입력'),
                    ),
                  ),
                ExpansionTile(
                  title: const Text('인식 원문과 다시 찍기'),
                  children: [
                    TextField(
                      controller: _rawTextController,
                      enabled: !isBusy,
                      minLines: 3,
                      maxLines: 8,
                      decoration: const InputDecoration(labelText: '인식 원문'),
                      onChanged: (_) => _markDirty(),
                    ),
                    ListTile(
                      title: const Text('추천 다시 만들기'),
                      enabled: !isBusy,
                      onTap: () async {
                        if (!await _confirmDiscardChanges(
                              title: '추천을 다시 만들까요?',
                              body: '현재 상호, 금액, 카테고리는 새 추천으로 바뀝니다.',
                              confirmLabel: '추천 다시 만들기',
                              force: draft.hasRawText ||
                                  draft.hasParsedStoreName ||
                                  draft.hasParsedAmount,
                            ) ||
                            !context.mounted) return;
                        await ref
                            .read(ocrCaptureProvider.notifier)
                            .refreshSuggestionsFromRawText(
                                _rawTextController.text);
                        if (context.mounted)
                          _hydrateFromDraft(ref.read(ocrCaptureProvider));
                      },
                    ),
                    ListTile(
                      title: const Text('OCR 다시 실행'),
                      enabled: draft.hasImage && !isBusy,
                      onTap: () async {
                        if (!await _confirmDiscardChanges(
                              title: '저장된 사진으로 OCR을 다시 실행할까요?',
                              body: '수정한 내용이 새 초안으로 바뀔 수 있어요.',
                              force: draft.hasRawText ||
                                  draft.hasParsedStoreName ||
                                  draft.hasParsedAmount,
                            ) ||
                            !context.mounted) return;
                        await ref
                            .read(ocrCaptureProvider.notifier)
                            .retryFromCapturedImage();
                        if (context.mounted)
                          _hydrateFromDraft(ref.read(ocrCaptureProvider));
                      },
                    ),
                    ListTile(
                      title: const Text('촬영 화면으로 돌아가기'),
                      enabled: !isBusy,
                      onTap: () async {
                        try {
                          await ref
                              .read(ocrCaptureProvider.notifier)
                              .flushPendingWrites();
                        } catch (_) {
                          return;
                        }
                        if (context.mounted) _openCamera();
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.sm),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: isBusy
                    ? null
                    : () => _continueToQuickEntry(
                        includeReview: true, validate: true),
                style: FilledButton.styleFrom(
                  disabledBackgroundColor: _isContinuing
                      ? Theme.of(context).colorScheme.primaryContainer
                      : null,
                ),
                icon: const Icon(Icons.arrow_forward_outlined),
                label: Text(_isContinuing
                    ? '저장 중…'
                    : parsedAmount == null
                        ? '금액 확인하기'
                        : '거래 입력 계속하기'),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _openCamera() {
    final router = GoRouter.of(context);
    if (router.canPop()) {
      router.pushReplacement('/ocr-capture');
    } else {
      router.go('/ocr-capture');
    }
  }

  Future<void> _continueToQuickEntry({
    required bool includeReview,
    bool validate = false,
  }) async {
    if (_isContinuing) return;
    final router = GoRouter.of(context);
    final reviewRoute = ModalRoute.of(context);
    bool stillHere() => mounted && reviewRoute?.isCurrent == true;
    setState(() => _isContinuing = true);
    try {
      String? categoryId;
      if (includeReview) {
        final controller = ref.read(ocrCaptureProvider.notifier);
        if (validate) {
          final previousCategory = ref.read(ocrCaptureProvider).categoryGuess;
          final editedCategory = _categoryController.text.trim();
          final categoryToSave =
              editedCategory == _categoryIdToLabel(previousCategory)
                  ? previousCategory ?? ''
                  : editedCategory;
          final saved = await controller.saveReviewEdits(
            rawText: _rawTextController.text,
            storeName: _storeNameController.text,
            amountText: _amountController.text,
            categoryGuess: categoryToSave,
          );
          if (!stillHere()) return;
          _hydrateFromDraft(ref.read(ocrCaptureProvider));
          if (!saved) return;
          List<QuickEntryCategoryOption> categories;
          try {
            categories =
                await ref.read(quickEntryCategoriesProvider('expense').future);
          } catch (_) {
            categories = const [];
          }
          if (!stillHere()) return;
          categoryId = _resolveCategoryId(
              ref.read(ocrCaptureProvider).categoryGuess, categories);
        } else {
          await controller.flushPendingWrites();
          if (!stillHere()) return;
        }
      }

      if (ref.read(quickEntrySubmitStateProvider)) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('거래를 저장 중이에요. 잠시 후 다시 시도해 주세요.')),
        );
        return;
      }
      final previousForm = ref.read(quickEntryFormProvider);
      final draft = ref.read(ocrCaptureProvider);
      final receipt = (draft.localId, includeReview);
      final merchant = draft.storeName?.trim() ?? '';
      final prefill = includeReview
          ? (
              amount: _sanitizeAmount(_amountController.text) ?? '',
              memo: merchant.isNotEmpty ? merchant : '수동 영수증 입력',
              categoryId: categoryId,
            )
          : null;
      // ponytail: Only reapply fields changed in this review. Other edits
      // made in the transaction form stay with that form.
      final resume = _returnedReceipt == receipt &&
          identical(previousForm, _returnedEntry);
      final quickEntry = ref.read(quickEntryFormProvider.notifier);
      if (!resume) {
        if (!await _confirmQuickEntryReplacement(previousForm) ||
            !stillHere()) {
          return;
        }
        if (ref.read(quickEntrySubmitStateProvider) ||
            !identical(previousForm, ref.read(quickEntryFormProvider))) {
          return;
        }

        quickEntry.reset();
        if (draft.localId case final draftId?) {
          quickEntry.setReceiptOrigin(draftId);
        }
      }
      if (prefill != null) {
        final previous = resume ? _returnedPrefill : null;
        if (prefill.amount != previous?.amount) {
          quickEntry.setAmount(prefill.amount);
        }
        if (prefill.memo != previous?.memo) {
          quickEntry.setMemo(prefill.memo);
        }
        if (prefill.categoryId != previous?.categoryId &&
            ref.read(quickEntryFormProvider).type ==
                TransactionEntryType.expense) {
          quickEntry.setCategory(prefill.categoryId);
        }
      }
      final saved = await router.push<bool>('/quick-entry');
      if (!stillHere()) return;
      if (saved == true) {
        _returnedEntry = null;
        _returnedReceipt = null;
        _returnedPrefill = null;
        if (router.canPop()) {
          router.pop();
        } else {
          router.go('/tools');
        }
      } else {
        _returnedEntry = ref.read(quickEntryFormProvider);
        _returnedReceipt = receipt;
        _returnedPrefill = prefill;
      }
    } catch (_) {
      if (stillHere()) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('수정 내용을 저장하지 못했어요. 다시 시도해 주세요.')),
        );
      }
    } finally {
      if (mounted) setState(() => _isContinuing = false);
    }
  }

  Future<bool> _confirmQuickEntryReplacement(QuickEntryFormState draft) async {
    if (draft.editingId != null) {
      return ref.read(quickEntryExitCoordinatorProvider).confirmExit();
    }
    final hasDraft = draft.amount.trim().isNotEmpty ||
        draft.memo.trim().isNotEmpty ||
        draft.occurredAt != null ||
        draft.type != TransactionEntryType.expense ||
        draft.accountId != null ||
        draft.fromAccountId != null ||
        draft.toAccountId != null ||
        draft.categoryId != null ||
        draft.notificationHistoryId != null ||
        draft.ocrDraftId != null;
    if (!hasDraft) return true;
    return await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('작성 중인 거래를 바꿀까요?'),
            content: const Text('지금 작성 중인 거래 내용은 저장되지 않아요.'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('계속 작성하기'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const Text('거래 바꾸기'),
              ),
            ],
          ),
        ) ??
        false;
  }

  void _syncControllersIfNeeded(OcrDraftState draft) {
    final draftKey = [
      draft.localId ?? '',
      draft.status.name,
      draft.rawText,
      draft.storeName ?? '',
      draft.amount?.toString() ?? '',
      draft.amountText ?? '',
      draft.categoryGuess ?? '',
      draft.errorMessage ?? '',
    ].join('|');

    if (_hasUnsavedChanges && _lastHydratedKey != null) {
      return;
    }

    if (_lastHydratedKey == draftKey) {
      return;
    }

    _hydrateFromDraft(draft);
  }

  void _hydrateFromDraft(OcrDraftState draft) {
    _replaceControllerText(_rawTextController, draft.rawText);
    _replaceControllerText(_storeNameController, draft.storeName ?? '');
    _replaceControllerText(
        _amountController, draft.amountText ?? draft.amount?.toString() ?? '');
    // 카테고리 ID를 한국어 레이블로 변환해서 표시
    final categoryLabel = _categoryIdToLabel(draft.categoryGuess);
    _replaceControllerText(_categoryController, categoryLabel);
    _lastHydratedKey = [
      draft.localId ?? '',
      draft.status.name,
      draft.rawText,
      draft.storeName ?? '',
      draft.amount?.toString() ?? '',
      draft.amountText ?? '',
      draft.categoryGuess ?? '',
      draft.errorMessage ?? '',
    ].join('|');
    _hasUnsavedChanges = false;
    _reviewBaseline = draft;
  }

  void _replaceControllerText(TextEditingController controller, String value) {
    controller.value = TextEditingValue(
      text: value,
      selection: TextSelection.collapsed(offset: value.length),
    );
  }

  void _markDirty() {
    final current = ref.read(ocrCaptureProvider);
    final categoryText = _categoryController.text;
    final category = categoryText == _categoryIdToLabel(current.categoryGuess)
        ? current.categoryGuess ?? ''
        : categoryText;
    ref.read(ocrCaptureProvider.notifier).updateReviewEdits(
          rawText: _rawTextController.text,
          storeName: _storeNameController.text,
          amountText: _amountController.text,
          categoryGuess: category,
        );
    setState(() {
      _hasUnsavedChanges = true;
    });
  }

  void _restoreReviewBaseline() {
    final baseline = _reviewBaseline;
    if (baseline == null) return;
    ref.read(ocrCaptureProvider.notifier).updateReviewEdits(
          rawText: baseline.rawText,
          storeName: baseline.storeName ?? '',
          amountText: baseline.amountText ?? baseline.amount?.toString() ?? '',
          categoryGuess: baseline.categoryGuess ?? '',
        );
    setState(() => _hydrateFromDraft(ref.read(ocrCaptureProvider)));
  }

  Future<bool> _confirmDiscardChanges({
    required String title,
    required String body,
    String confirmLabel = '변경 내용 버리기',
    bool force = false,
  }) async {
    if (!_hasUnsavedChanges && !force) {
      return true;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(title),
          content: Text(body),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('계속 수정하기'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(confirmLabel),
            ),
          ],
        );
      },
    );

    return confirmed ?? false;
  }

  /// 카테고리 ID(예: 'expense-food')를 한국어 표시 이름으로 변환한다.
  String _categoryIdToLabel(String? categoryId) {
    if (categoryId == null || categoryId.isEmpty) return '';
    const labels = <String, String>{
      'expense-food': '식비',
      'expense-cafe-snack': '카페/간식',
      'expense-groceries': '장보기',
      'expense-transport': '교통',
      'expense-housing-utilities': '주거/통신',
      'expense-shopping': '쇼핑/패션',
      'expense-household': '생활용품',
      'expense-health': '의료/건강',
      'expense-leisure': '취미/여가',
      'expense-subscriptions': '구독/디지털',
      'expense-gifts': '경조사/선물',
      'expense-other': '기타 지출',
      'income-salary': '급여',
      'income-allowance': '용돈/지원',
      'income-side-income': '부수입',
      'income-resale': '중고판매',
      'income-refund': '환급/캐시백',
      'income-interest-dividend': '이자/배당',
      'income-other': '기타 수입',
    };
    return labels[categoryId] ?? categoryId;
  }

  String? _resolveCategoryId(
    String? candidate,
    List<QuickEntryCategoryOption> categories,
  ) {
    final value = candidate?.trim();
    if (value == null || value.isEmpty) return null;
    final expenseCategories =
        categories.where((category) => category.type == 'expense');
    for (final category in expenseCategories) {
      if (category.id == value) return category.id;
    }
    final matches =
        expenseCategories.where((category) => category.name == value).toList();
    return matches.length == 1 ? matches.single.id : null;
  }

  String? _sanitizeAmount(String rawValue) {
    final digitsOnly = rawValue.replaceAll(RegExp(r'[^0-9]'), '');
    if (digitsOnly.isEmpty) {
      return null;
    }

    return digitsOnly;
  }
}

class _EmptyReviewState extends StatelessWidget {
  const _EmptyReviewState();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.receipt_long_outlined,
            size: 36,
            color: Colors.black.withValues(alpha: 0.60),
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            '검토할 OCR 초안이 없습니다',
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            '먼저 영수증을 촬영해 초안을 만든 뒤 다시 오거나, 바로 수동 입력으로 넘어갈 수 있습니다.',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ],
      ),
    );
  }
}

class _InlineError extends StatelessWidget {
  const _InlineError({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.expense.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.error_outline, color: AppColors.expense),
          const SizedBox(width: AppSpacing.sm),
          Expanded(child: Text(message)),
        ],
      ),
    );
  }
}
