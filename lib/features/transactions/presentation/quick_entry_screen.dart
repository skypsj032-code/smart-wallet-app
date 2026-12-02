import 'dart:developer' as developer;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/theme/app_radius.dart';
import '../../../core/constants/app_spacing.dart';
import '../../../shared/widgets/glass_card.dart';
import '../../../shared/widgets/app_scaffold.dart';
import '../../../shared/widgets/transaction_amount_field.dart';
import '../../ocr/application/ocr_capture_provider.dart';
import '../../ocr/data/ocr_draft_repository.dart';
import '../application/quick_entry_category_actions_provider.dart';
import '../application/quick_entry_exit_coordinator.dart';
import '../application/quick_entry_form_provider.dart';
import '../application/quick_entry_options_provider.dart';
import '../data/transaction_repository.dart';

class QuickEntryScreen extends ConsumerStatefulWidget {
  const QuickEntryScreen({super.key});

  @override
  ConsumerState<QuickEntryScreen> createState() => _QuickEntryScreenState();
}

enum _EditExitChoice { keepEditing, discard, save }

class _QuickEntryScreenState extends ConsumerState<QuickEntryScreen>
    with RestorationMixin {
  final _amountController = RestorableTextEditingController();
  final _memoController = RestorableTextEditingController();
  late final FocusNode _amountFocusNode;
  late final FocusNode _memoFocusNode;
  late final QuickEntryExitCoordinator _exitCoordinator;
  bool _allowDirectPop = false;

  /// OS 프로세스 킬 후 복원 중일 때 true.
  /// 첫 build()에서 Riverpod→컨트롤러 동기화를 건너뛰고
  /// 대신 컨트롤러→Riverpod 방향으로 복원한다.
  bool _isRestoring = false;

  @override
  String? get restorationId => 'quick_entry_screen';

  @override
  void restoreState(RestorationBucket? oldBucket, bool initialRestore) {
    registerForRestoration(_amountController, 'amount');
    registerForRestoration(_memoController, 'memo');
    if (initialRestore) {
      _isRestoring = _amountController.value.text.isNotEmpty ||
          _memoController.value.text.isNotEmpty;
    }
  }

  @override
  void initState() {
    super.initState();
    _amountFocusNode = FocusNode();
    _memoFocusNode = FocusNode();
    _exitCoordinator = ref.read(quickEntryExitCoordinatorProvider);
    _exitCoordinator.attach(this, _confirmEditingExit);
  }

  @override
  void dispose() {
    _exitCoordinator.detach(this);
    _amountController.dispose();
    _memoController.dispose();
    _amountFocusNode.dispose();
    _memoFocusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final form = ref.watch(quickEntryFormProvider);
    final isSubmitting = ref.watch(quickEntrySubmitStateProvider);
    final isEditing = form.editingId != null;
    final isTransfer = form.type == TransactionEntryType.transfer;
    final occurredAt = form.occurredAt ?? DateTime.now();
    final accountsAsync = ref.watch(quickEntryAccountsProvider);
    final categoryType = _categoryTypeFor(form.type);
    final categoriesAsync = ref.watch(
      quickEntryCategoriesProvider(categoryType),
    );

    if (_isRestoring) {
      // 복원 첫 프레임: 컨트롤러에 저장된 값 → Riverpod으로 역방향 동기화.
      // _syncController를 건너뛰어 복원된 텍스트가 빈 Riverpod 값에 덮이는 것을 방지.
      _isRestoring = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final notifier = ref.read(quickEntryFormProvider.notifier);
        final restoredAmount = _amountController.value.text;
        final restoredMemo = _memoController.value.text;
        if (restoredAmount.isNotEmpty) notifier.setAmount(restoredAmount);
        if (restoredMemo.isNotEmpty) notifier.setMemo(restoredMemo);
      });
    } else {
      _syncController(_amountController.value, form.amount);
      _syncController(_memoController.value, form.memo);
    }

    accountsAsync.whenData((accounts) {
      if (_allowDirectPop || isSubmitting || accounts.isEmpty) {
        return;
      }

      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _allowDirectPop) return;
        final current = ref.read(quickEntryFormProvider);
        final notifier = ref.read(quickEntryFormProvider.notifier);

        if (current.type == TransactionEntryType.transfer) {
          if (current.fromAccountId == null) {
            notifier.setFromAccount(accounts.first.id);
          }
          if (accounts.length > 1 && current.toAccountId == null) {
            notifier.setToAccount(accounts[1].id);
          }
          return;
        }

        if (current.accountId == null) {
          notifier.setAccount(accounts.first.id);
        }
      });
    });

    categoriesAsync.whenData((categories) {
      if (!_allowDirectPop &&
          !isSubmitting &&
          !isEditing &&
          form.type != TransactionEntryType.transfer &&
          form.categoryId == null &&
          categories.isNotEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || _allowDirectPop) return;
          final current = ref.read(quickEntryFormProvider);
          if (current.editingId == null &&
              current.categoryId == null &&
              _categoryTypeFor(current.type) == categoryType) {
            ref
                .read(quickEntryFormProvider.notifier)
                .setCategory(categories.first.id);
          }
        });
      }
    });

    final accountOptions =
        accountsAsync.asData?.value ?? const <QuickEntryAccountOption>[];
    final categoryOptions =
        categoriesAsync.asData?.value ?? const <QuickEntryCategoryOption>[];
    final selectedAccountName =
        _selectedAccountName(accountOptions, form.accountId);
    final selectedSourceName =
        _selectedAccountName(accountOptions, form.fromAccountId);
    final selectedDestinationName =
        _selectedAccountName(accountOptions, form.toAccountId);
    final selectedCategoryName =
        _selectedCategoryName(categoryOptions, form.categoryId);
    final validationMessages = _validationMessages(form);

    final fields = <Widget>[
      if (isEditing) ...[
        _EditingBanner(
          isSubmitting: isSubmitting,
          onReset: () => _exitCoordinator.confirmExit(),
        ),
        const SizedBox(height: AppSpacing.md),
      ],
      _AmountPanel(
        autofocus: !isEditing && form.amount.isEmpty,
        controller: _amountController.value,
        memoController: _memoController.value,
        isSubmitting: isSubmitting,
        amountFocusNode: _amountFocusNode,
        memoFocusNode: _memoFocusNode,
        form: form,
        onAmountChanged: ref.read(quickEntryFormProvider.notifier).setAmount,
        onMemoChanged: ref.read(quickEntryFormProvider.notifier).setMemo,
      ),
      const SizedBox(height: AppSpacing.sm),
      SegmentedButton<TransactionEntryType>(
        segments: const [
          ButtonSegment(
            value: TransactionEntryType.expense,
            label: Text('지출'),
          ),
          ButtonSegment(
            value: TransactionEntryType.income,
            label: Text('수입'),
          ),
          ButtonSegment(
            value: TransactionEntryType.transfer,
            label: Text('이체'),
          ),
        ],
        selected: {form.type},
        onSelectionChanged: (selection) {
          ref.read(quickEntryFormProvider.notifier).setType(selection.first);
        },
      ),
      const SizedBox(height: AppSpacing.sm),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: () => _pickOccurredAt(context, ref, occurredAt),
          icon: const Icon(Icons.schedule_outlined),
          label: Text(_formatOccurredAt(occurredAt)),
        ),
      ),
      if (accountsAsync.hasError)
        const _InlineErrorText(message: '계좌를 불러오지 못했어요.'),
      if (!isTransfer && categoriesAsync.hasError)
        const _InlineErrorText(message: '카테고리를 불러오지 못했어요.'),
      if (validationMessages.isNotEmpty) ...[
        const SizedBox(height: AppSpacing.md),
        _ValidationCard(messages: validationMessages),
      ],
      const SizedBox(height: AppSpacing.md),
    ];
    final actions = Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: _ChoiceButton(
                  label: isTransfer ? '보내는 계좌' : '계좌',
                  value: accountsAsync.hasValue &&
                          accountOptions.length < (isTransfer ? 2 : 1)
                      ? '추가'
                      : isTransfer
                          ? selectedSourceName
                          : selectedAccountName,
                  onPressed: !accountsAsync.hasValue
                      ? null
                      : () {
                          if (accountOptions.length < (isTransfer ? 2 : 1)) {
                            context.push('/accounts');
                          } else if (isTransfer) {
                            _openTransferAccountPicker(context, ref,
                                accountOptions, form.fromAccountId,
                                isSource: true);
                          } else {
                            _openSingleAccountPicker(
                                context, ref, accountOptions, form.accountId);
                          }
                        },
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: _ChoiceButton(
                  label: isTransfer ? '받는 계좌' : '카테고리',
                  value: isTransfer
                      ? selectedDestinationName
                      : categoriesAsync.hasValue && categoryOptions.isEmpty
                          ? '추가'
                          : selectedCategoryName ?? (isEditing ? '미분류' : null),
                  onPressed: isTransfer
                      ? !accountsAsync.hasValue
                          ? null
                          : () {
                              if (accountOptions.length < 2) {
                                context.push('/accounts');
                              } else {
                                _openTransferAccountPicker(context, ref,
                                    accountOptions, form.toAccountId,
                                    isSource: false);
                              }
                            }
                      : !categoriesAsync.hasValue
                          ? null
                          : () {
                              if (categoryOptions.isEmpty) {
                                _createCategoryFromEmptyState(
                                    context, ref, form);
                              } else {
                                _openCategoryPicker(
                                    context, ref, categoryOptions, form);
                              }
                            },
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: form.canSubmit &&
                      accountOptions.length >= (isTransfer ? 2 : 1) &&
                      !isSubmitting
                  ? _submit
                  : null,
              icon: isSubmitting
                  ? SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                    )
                  : Icon(isEditing ? Icons.check_rounded : Icons.save_outlined),
              label: Text(isSubmitting
                  ? '저장 중…'
                  : isEditing
                      ? '거래 수정하기'
                      : '거래 저장하기'),
            ),
          ),
        ],
      ),
    );
    final screen = AppScaffold(
      title: _heroTitleFor(form.type, isEditing),
      hideGlobalQuickPanel: true,
      body: LayoutBuilder(
        builder: (context, constraints) {
          // ponytail: Reserve room for a field after the two action rows.
          // In a short viewport, let all controls share the same scroll.
          final twoLineLabel = MediaQuery.textScalerOf(context).scale(24);
          final pinActions = constraints.maxHeight >=
              kMinInteractiveDimension * 3 + twoLineLabel * 2;
          return Column(
            children: [
              Expanded(
                child: ListView(
                  keyboardDismissBehavior: pinActions
                      ? ScrollViewKeyboardDismissBehavior.onDrag
                      : ScrollViewKeyboardDismissBehavior.manual,
                  children: [...fields, if (!pinActions) actions],
                ),
              ),
              if (pinActions) actions,
            ],
          );
        },
      ),
    );
    return PopScope<void>(
      canPop: _allowDirectPop,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && !_allowDirectPop && !isSubmitting) {
          _requestExitAndLeave();
        }
      },
      child: AbsorbPointer(absorbing: isSubmitting, child: screen),
    );
  }

  Future<bool> _confirmEditingExit() async {
    if (!mounted) return false;
    final form = ref.read(quickEntryFormProvider);
    if (form.editingId == null) return true;
    if (ref.read(quickEntrySubmitStateProvider)) return false;

    final choice = await showDialog<_EditExitChoice>(
      context: context,
      useRootNavigator: false,
      builder: (dialogContext) => AlertDialog(
        title: const Text('수정 내용을 저장할까요?'),
        content: const Text('저장하지 않으면 이번에 수정한 내용이 사라져요.'),
        actions: [
          TextButton(
            onPressed: () =>
                Navigator.of(dialogContext).pop(_EditExitChoice.keepEditing),
            child: const Text('계속 수정'),
          ),
          TextButton(
            onPressed: () =>
                Navigator.of(dialogContext).pop(_EditExitChoice.discard),
            child: const Text('저장 안 함'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(dialogContext).pop(_EditExitChoice.save),
            child: const Text('저장'),
          ),
        ],
      ),
    );
    if (!mounted || choice == null || choice == _EditExitChoice.keepEditing) {
      return false;
    }
    if (choice == _EditExitChoice.discard) {
      ref.read(quickEntryFormProvider.notifier).reset();
      return true;
    }

    final current = ref.read(quickEntryFormProvider);
    if (!current.canSubmit) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('저장할 수 있도록 항목을 먼저 확인해 주세요.')),
      );
      return false;
    }
    return _persist(current);
  }

  Future<void> _requestExitAndLeave() async {
    if (await _exitCoordinator.confirmExit() && mounted) _leaveScreen();
  }

  void _leaveScreen({bool saved = false}) {
    if (!mounted || _allowDirectPop) return;
    if (ref.read(quickEntryFormProvider).editingId == null) {
      ref.read(quickEntryFormProvider.notifier).abandonFailedSaveRestoration();
    }
    setState(() => _allowDirectPop = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (context.canPop()) {
        context.pop(saved);
      } else {
        context.go('/timeline');
      }
    });
  }

  List<String> _validationMessages(QuickEntryFormState form) {
    return <String>[
      if (form.hasTransferAccountConflict) '보내는 계좌와 받는 계좌는 서로 달라야 해요.',
    ];
  }

  void _syncController(TextEditingController controller, String value) {
    if (controller.text == value) {
      return;
    }

    controller.value = TextEditingValue(
      text: value,
      selection: TextSelection.collapsed(offset: value.length),
    );
  }

  Future<void> _openCategoryPicker(
    BuildContext context,
    WidgetRef ref,
    List<QuickEntryCategoryOption> categories,
    QuickEntryFormState form,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final state = this;
    final parentContext = context;
    final selected = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (context) {
        final navigator = Navigator.of(context);
        return SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final category in categories)
                ListTile(
                  title: Text(category.name),
                  subtitle: category.id == form.categoryId
                      ? const Text('길게 눌러 카테고리 관리')
                      : null,
                  selected: category.id == form.categoryId,
                  onTap: () => navigator.pop(category.id),
                  onLongPress: () => navigator.pop('__manage__${category.id}'),
                ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.add),
                title: const Text('카테고리 추가'),
                onTap: () => navigator.pop('__create__'),
              ),
            ],
          ),
        );
      },
    );

    if (!context.mounted || selected == null) {
      return;
    }

    if (selected == '__create__') {
      await state._showCreateCategoryDialog(
        ref,
        form,
        (ref, form) async {
          final controller = TextEditingController();
          try {
            return await showDialog<String>(
              context: parentContext,
              builder: (dialogContext) {
                return AlertDialog(
                  title: const Text('카테고리 추가'),
                  content: TextField(
                    controller: controller,
                    autofocus: true,
                    decoration: const InputDecoration(
                      hintText: '새 카테고리 이름',
                    ),
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.of(dialogContext).pop(),
                      child: const Text('취소'),
                    ),
                    FilledButton(
                      onPressed: () async {
                        final navigator = Navigator.of(dialogContext);
                        final createdId = await ref
                            .read(quickEntryCategoryActionsProvider)
                            .createCategory(
                              name: controller.text,
                              type: _categoryTypeFor(form.type),
                            );
                        navigator.pop(createdId);
                      },
                      child: const Text('추가'),
                    ),
                  ],
                );
              },
            );
          } finally {
            controller.dispose();
          }
        },
      );
      return;
    }

    if (selected.startsWith('__manage__')) {
      final categoryId = selected.replaceFirst('__manage__', '');
      final category = categories.firstWhere((item) => item.id == categoryId);
      await state._showManageCategoryActions(
          context, ref, category, form, messenger);
      return;
    }

    ref.read(quickEntryFormProvider.notifier).setCategory(selected);
  }

  Future<void> _openSingleAccountPicker(
    BuildContext context,
    WidgetRef ref,
    List<QuickEntryAccountOption> accounts,
    String? selectedId,
  ) async {
    final selected = await showModalBottomSheet<String>(
      context: context,
      builder: (context) {
        final navigator = Navigator.of(context);
        return SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final account in accounts)
                ListTile(
                  title: Text(account.name),
                  selected: account.id == selectedId,
                  onTap: () => navigator.pop(account.id),
                ),
            ],
          ),
        );
      },
    );

    if (!context.mounted || selected == null) {
      return;
    }

    ref.read(quickEntryFormProvider.notifier).setAccount(selected);
  }

  String? _selectedAccountName(
    List<QuickEntryAccountOption> accounts,
    String? selectedId,
  ) {
    for (final account in accounts) {
      if (account.id == selectedId) {
        return account.name;
      }
    }

    return null;
  }

  String? _selectedCategoryName(
    List<QuickEntryCategoryOption> categories,
    String? selectedId,
  ) {
    for (final category in categories) {
      if (category.id == selectedId) {
        return category.name;
      }
    }

    return null;
  }

  Future<void> _openTransferAccountPicker(
    BuildContext context,
    WidgetRef ref,
    List<QuickEntryAccountOption> accounts,
    String? selectedId, {
    required bool isSource,
  }) async {
    final selected = await showModalBottomSheet<String>(
      context: context,
      builder: (context) {
        final navigator = Navigator.of(context);
        return SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final account in accounts)
                ListTile(
                  title: Text(account.name),
                  selected: account.id == selectedId,
                  onTap: () => navigator.pop(account.id),
                ),
            ],
          ),
        );
      },
    );

    if (!context.mounted || selected == null) {
      return;
    }

    final notifier = ref.read(quickEntryFormProvider.notifier);
    if (isSource) {
      notifier.setFromAccount(selected);
    } else {
      notifier.setToAccount(selected);
    }
  }

  Future<String?> _showCreateCategoryDialog(
    WidgetRef ref,
    QuickEntryFormState form,
    Future<String?> Function(WidgetRef ref, QuickEntryFormState form)
        openDialog,
  ) async {
    final createdId = await openDialog(ref, form);
    if (createdId != null) {
      ref.read(quickEntryFormProvider.notifier).setCategory(createdId);
    }
    return createdId;
  }

  Future<void> _showManageCategoryActions(
    BuildContext context,
    WidgetRef ref,
    QuickEntryCategoryOption category,
    QuickEntryFormState form,
    ScaffoldMessengerState messenger,
  ) async {
    final manageContext = context;
    final action = await showModalBottomSheet<String>(
      context: manageContext,
      builder: (context) {
        final navigator = Navigator.of(context);
        return SafeArea(
          child: Wrap(
            children: [
              ListTile(
                leading: const Icon(Icons.edit_outlined),
                title: const Text('이름 변경'),
                onTap: () => navigator.pop('edit'),
              ),
              ListTile(
                leading: const Icon(Icons.delete_outline),
                title: const Text('삭제'),
                onTap: () => navigator.pop('delete'),
              ),
            ],
          ),
        );
      },
    );

    if (!context.mounted || action == null) {
      return;
    }

    if (action == 'edit') {
      final state = this;
      await state._showRenameCategoryDialog(context, ref, category, messenger);
      return;
    }

    final confirmed = await showDialog<bool>(
      context: manageContext,
      builder: (context) {
        return AlertDialog(
          title: const Text('카테고리 삭제'),
          content: Text('`${category.name}` 카테고리를 삭제할까요?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('취소'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('삭제'),
            ),
          ],
        );
      },
    );

    if (!context.mounted) {
      return;
    }

    if (confirmed == true) {
      await ref.read(quickEntryCategoryActionsProvider).deleteCategory(
            localId: category.id,
          );
      if (form.categoryId == category.id) {
        ref.read(quickEntryFormProvider.notifier).setCategory(null);
      }
    }
  }

  Future<void> _createCategoryFromEmptyState(
    BuildContext context,
    WidgetRef ref,
    QuickEntryFormState form,
  ) async {
    await _showCreateCategoryDialog(
      ref,
      form,
      (ref, form) async {
        final controller = TextEditingController();
        try {
          return await showDialog<String>(
            context: context,
            builder: (dialogContext) {
              return AlertDialog(
                title: const Text('카테고리 만들기'),
                content: TextField(
                  controller: controller,
                  autofocus: true,
                  decoration: const InputDecoration(
                    hintText: '새 카테고리 이름',
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.of(dialogContext).pop(),
                    child: const Text('취소'),
                  ),
                  FilledButton(
                    onPressed: () async {
                      final navigator = Navigator.of(dialogContext);
                      final createdId = await ref
                          .read(quickEntryCategoryActionsProvider)
                          .createCategory(
                            name: controller.text,
                            type: _categoryTypeFor(form.type),
                          );
                      navigator.pop(createdId);
                    },
                    child: const Text('만들기'),
                  ),
                ],
              );
            },
          );
        } finally {
          controller.dispose();
        }
      },
    );
  }

  Future<void> _showRenameCategoryDialog(
    BuildContext context,
    WidgetRef ref,
    QuickEntryCategoryOption category,
    ScaffoldMessengerState messenger,
  ) async {
    final renameContext = context;
    final controller = TextEditingController(text: category.name);

    try {
      await showDialog<void>(
        context: renameContext,
        builder: (context) {
          return AlertDialog(
            title: const Text('카테고리 이름 변경'),
            content: TextField(
              controller: controller,
              autofocus: true,
              decoration: const InputDecoration(
                hintText: '바꿀 카테고리 이름',
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('취소'),
              ),
              FilledButton(
                onPressed: () async {
                  final navigator = Navigator.of(context);
                  try {
                    await ref
                        .read(quickEntryCategoryActionsProvider)
                        .renameCategory(
                          localId: category.id,
                          name: controller.text,
                        );
                    navigator.pop();
                  } catch (error) {
                    messenger.showSnackBar(SnackBar(content: Text('$error')));
                  }
                },
                child: const Text('저장'),
              ),
            ],
          );
        },
      );
    } finally {
      controller.dispose();
    }
  }

  String _labelForType(TransactionEntryType type) {
    switch (type) {
      case TransactionEntryType.expense:
        return '지출';
      case TransactionEntryType.income:
        return '수입';
      case TransactionEntryType.transfer:
        return '이체';
    }
  }

  String _heroTitleFor(TransactionEntryType type, bool isEditing) {
    return '${_labelForType(type)} ${isEditing ? '수정' : '기록'}';
  }

  String _categoryTypeFor(TransactionEntryType type) {
    switch (type) {
      case TransactionEntryType.expense:
        return 'expense';
      case TransactionEntryType.income:
        return 'income';
      case TransactionEntryType.transfer:
        return 'transfer_reserved';
    }
  }

  Future<void> _submit() async {
    final form = ref.read(quickEntryFormProvider);
    if (!form.canSubmit) return;
    if (await _persist(form) && mounted) _leaveScreen(saved: true);
  }

  Future<bool> _persist(QuickEntryFormState form) async {
    final submission = ref.read(quickEntrySubmitStateProvider.notifier);
    final notice = ref.read(quickEntrySaveNoticeProvider.notifier);
    if (submission.state) return false;
    final formController = ref.read(quickEntryFormProvider.notifier);
    final repository = ref.read(transactionRepositoryProvider);
    final receiptId = form.ocrDraftId;
    final receipt =
        receiptId == null ? null : ref.read(ocrCaptureProvider.notifier);
    final releaseForm = formController.retainDuringSave();
    FocusScope.of(context).unfocus();
    submission.state = true;
    try {
      if (form.editingId != null) {
        await repository.updateFromQuickEntry(form);
      } else {
        await repository.createFromQuickEntry(form);
        if (receiptId != null) receipt?.clearRecordedDraft(receiptId);
      }
      developer.log('quick_entry_submit_success', name: 'quick_entry');
      final cleared = formController.clearIfCurrent(form);
      final message = form.editingId != null
          ? '${_labelForType(form.type)} 거래를 수정했어요.'
          : '${_labelForType(form.type)} 거래를 저장했어요.';

      notice.state = QuickEntrySaveNotice(
          message: message, closeEditor: !mounted && cleared);
      return cleared;
    } on OcrDraftUnavailableError {
      formController.retainAfterFailedSave();
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) {
        notice.state = const QuickEntrySaveNotice(
          message: '영수증 초안을 찾을 수 없어요.',
          closeEditor: false,
        );
        return false;
      }
      final keepEditing = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('영수증 초안을 찾을 수 없어요'),
          content: const Text('이미 기록했는지 내역에서 확인해 주세요.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('닫기'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('직접 입력으로 계속'),
            ),
          ],
        ),
      );
      if (mounted && keepEditing == true) {
        formController.detachReceiptIfCurrent(form);
      }
      return false;
    } catch (error, stackTrace) {
      formController.retainAfterFailedSave();
      developer.log(
        'quick_entry_submit_failed error=$error',
        name: 'quick_entry',
        error: error,
        stackTrace: stackTrace,
      );
      final message =
          form.editingId != null ? '거래를 수정하지 못했어요.' : '거래를 저장하지 못했어요.';
      notice.state = QuickEntrySaveNotice(message: message, closeEditor: false);
      return false;
    } finally {
      try {
        submission.state = false;
      } on StateError {
        // The whole provider container may have been disposed during save.
      }
      releaseForm();
    }
  }

  Future<void> _pickOccurredAt(
    BuildContext context,
    WidgetRef ref,
    DateTime initialValue,
  ) async {
    final pickedDate = await showDatePicker(
      context: context,
      initialDate: initialValue,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );

    if (pickedDate == null || !context.mounted) {
      return;
    }

    final pickedTime = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(initialValue),
    );

    if (pickedTime == null) {
      return;
    }

    ref.read(quickEntryFormProvider.notifier).setOccurredAt(
          DateTime(
            pickedDate.year,
            pickedDate.month,
            pickedDate.day,
            pickedTime.hour,
            pickedTime.minute,
          ),
        );
  }

  String _formatOccurredAt(DateTime value) {
    final year = value.year.toString().padLeft(4, '0');
    final month = value.month.toString().padLeft(2, '0');
    final day = value.day.toString().padLeft(2, '0');
    final hour = value.hour.toString().padLeft(2, '0');
    final minute = value.minute.toString().padLeft(2, '0');
    final now = DateTime.now();
    if (DateUtils.isSameDay(now, value)) return '오늘 $hour:$minute';
    if (now.year == value.year)
      return '${value.month}월 ${value.day}일 $hour:$minute';
    return '$year-$month-$day $hour:$minute';
  }
}

class _EditingBanner extends StatelessWidget {
  const _EditingBanner({
    required this.isSubmitting,
    required this.onReset,
  });

  final bool isSubmitting;
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.primaryContainer,
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Row(
        children: [
          const Icon(Icons.edit_outlined),
          const SizedBox(width: AppSpacing.sm),
          const Expanded(
            child: Text(
              '거래 수정 중',
            ),
          ),
          TextButton(
            onPressed: isSubmitting ? null : onReset,
            child: const Text('취소'),
          ),
        ],
      ),
    );
  }
}

class _AmountPanel extends StatelessWidget {
  const _AmountPanel({
    required this.controller,
    required this.memoController,
    required this.autofocus,
    required this.isSubmitting,
    required this.form,
    required this.onAmountChanged,
    required this.onMemoChanged,
    this.amountFocusNode,
    this.memoFocusNode,
  });

  final TextEditingController controller;
  final TextEditingController memoController;
  final bool autofocus;
  final bool isSubmitting;
  final FocusNode? amountFocusNode;
  final FocusNode? memoFocusNode;
  final QuickEntryFormState form;
  final ValueChanged<String> onAmountChanged;
  final ValueChanged<String> onMemoChanged;

  @override
  Widget build(BuildContext context) {
    final invalidAmount = controller.text.isNotEmpty && !form.hasPositiveAmount;

    return GlassCard(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TransactionAmountField(
            controller: controller,
            autofocus: autofocus,
            readOnly: isSubmitting,
            focusNode: amountFocusNode,
            onChanged: onAmountChanged,
            onSubmitted: (_) => memoFocusNode?.requestFocus(),
            errorText: invalidAmount ? '금액은 1원 이상이어야 해요.' : null,
            maxLength: 12,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          ),
          const SizedBox(height: AppSpacing.sm),
          TextField(
            controller: memoController,
            readOnly: isSubmitting,
            focusNode: memoFocusNode,
            onChanged: onMemoChanged,
            maxLines: 2,
            minLines: 1,
            textInputAction: TextInputAction.done,
            decoration: const InputDecoration(
              labelText: '메모',
            ),
          ),
        ],
      ),
    );
  }
}

class _ChoiceButton extends StatelessWidget {
  const _ChoiceButton({
    required this.label,
    required this.value,
    required this.onPressed,
  });

  final String label;
  final String? value;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return OutlinedButton(
      onPressed: onPressed == null
          ? null
          : () {
              FocusScope.of(context).unfocus();
              onPressed!();
            },
      style: OutlinedButton.styleFrom(
        backgroundColor: theme.colorScheme.surface.withValues(alpha: 0.38),
        minimumSize: const Size(0, 48),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: theme.textTheme.labelMedium),
                Text(value ?? '선택',
                    maxLines: 1, overflow: TextOverflow.ellipsis),
              ],
            ),
          ),
          const Icon(Icons.expand_more, size: 18),
        ],
      ),
    );
  }
}

class _ValidationCard extends StatelessWidget {
  const _ValidationCard({required this.messages});

  final List<String> messages;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: theme.colorScheme.error.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(
          color: theme.colorScheme.error.withValues(alpha: 0.18),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(
              Icons.info_outline_rounded,
              size: 16,
              color: theme.colorScheme.error,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              messages.join(' '),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _InlineErrorText extends StatelessWidget {
  const _InlineErrorText({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text(
      message,
      style: theme.textTheme.bodySmall?.copyWith(
        color: theme.colorScheme.error,
      ),
    );
  }
}
