import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class TransactionAmountField extends StatelessWidget {
  const TransactionAmountField({
    super.key,
    required this.controller,
    required this.onChanged,
    this.focusNode,
    this.onSubmitted,
    this.autofocus = false,
    this.readOnly = false,
    this.errorText,
    this.inputFormatters,
    this.maxLength,
  });

  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final FocusNode? focusNode;
  final ValueChanged<String>? onSubmitted;
  final bool autofocus;
  final bool readOnly;
  final String? errorText;
  final List<TextInputFormatter>? inputFormatters;
  final int? maxLength;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final numberStyle = theme.textTheme.headlineMedium?.copyWith(
      color: theme.colorScheme.onSurface,
      fontWeight: FontWeight.w700,
    );
    return TextField(
      controller: controller,
      focusNode: focusNode,
      autofocus: autofocus,
      readOnly: readOnly,
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      textInputAction: TextInputAction.next,
      keyboardType: TextInputType.number,
      textAlign: TextAlign.end,
      style: numberStyle,
      decoration: InputDecoration(
        labelText: '금액',
        floatingLabelBehavior: FloatingLabelBehavior.always,
        hintText: '0',
        hintStyle:
            numberStyle?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        suffixText: '원',
        errorText: errorText,
        counterText: '',
      ),
      maxLength: maxLength,
      inputFormatters: inputFormatters,
    );
  }
}
