import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'quick_entry_form_provider.dart';

typedef QuickEntryExitHandler = Future<bool> Function();

/// Lets shell navigation ask the active editor before replacing its draft.
class QuickEntryExitCoordinator {
  final Map<Object, QuickEntryExitHandler> _handlers = {};
  Object? _askingOwner;

  void attach(Object owner, QuickEntryExitHandler handler) {
    _handlers.remove(owner);
    _handlers[owner] = handler;
  }

  void detach(Object owner) {
    _handlers.remove(owner);
    // A lock redirect can dispose the editor while its dialog is open.
    // Do not let the abandoned dialog block a newly mounted editor.
    if (identical(_askingOwner, owner)) _askingOwner = null;
  }

  Future<bool> confirmExit() async {
    if (_askingOwner != null || _handlers.isEmpty) return false;
    final owner = _handlers.keys.last;
    final handler = _handlers[owner]!;
    _askingOwner = owner;
    try {
      return await handler();
    } finally {
      if (identical(_askingOwner, owner)) _askingOwner = null;
    }
  }
}

final quickEntryExitCoordinatorProvider =
    Provider<QuickEntryExitCoordinator>((ref) => QuickEntryExitCoordinator());

/// Don't silently replace an unfinished new entry or an existing edit.
Future<bool> confirmReplacingQuickEntryDraft(
  BuildContext context,
  WidgetRef ref, {
  String? continueLabel,
}) async {
  if (ref.read(quickEntrySubmitStateProvider)) return false;
  final draft = ref.read(quickEntryFormProvider);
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
      draft.notificationHistoryId != null;
  if (!hasDraft) return true;
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(
          continueLabel == null ? '작성 중인 내용을 버리고 알림을 열까요?' : '작성 중인 거래를 바꿀까요?'),
      content: const Text('지금 작성 중인 거래 내용은 저장되지 않아요.'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: const Text('취소'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialogContext, true),
          child: Text(continueLabel ?? '알림 열기'),
        ),
      ],
    ),
  );
  return confirmed == true &&
      context.mounted &&
      !ref.read(quickEntrySubmitStateProvider) &&
      identical(draft, ref.read(quickEntryFormProvider));
}
