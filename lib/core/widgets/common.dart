import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../errors/app_exception.dart';
import '../theme/app_theme.dart';
import '../utils/haptics.dart';
import 'ds.dart';

/// The DIU Pulse logo (rounded square) from assets/brand/logo.png.
class AppLogo extends StatelessWidget {
  const AppLogo({super.key, this.size = 96, this.heroTag});

  final double size;
  final String? heroTag;

  @override
  Widget build(BuildContext context) {
    final img = Image.asset(
      'assets/brand/logo.png',
      width: size,
      height: size,
      semanticLabel: 'DIU Pulse logo',
      filterQuality: FilterQuality.medium,
    );
    return heroTag == null ? img : Hero(tag: heroTag!, child: img);
  }
}

/// Floating snackbar helper. Errors also give a short vibration (spec 10).
void showSnack(
  BuildContext context,
  String message, {
  bool error = false,
  bool success = false,
  String? actionLabel,
  VoidCallback? onAction,
}) {
  if (error) Haptics.error();
  final messenger = ScaffoldMessenger.maybeOf(context);
  messenger?.hideCurrentSnackBar();
  messenger?.showSnackBar(
    SnackBar(
      content: Row(
        children: [
          Icon(
            error
                ? LucideIcons.circleAlert
                : success
                    ? LucideIcons.circleCheck
                    : LucideIcons.info,
            color: error
                ? const Color(0xFFF4A3AE)
                : (Theme.of(context).brightness == Brightness.dark ? AppColors.leafDark : AppColors.leafLight),
            size: 20,
          ),
          const SizedBox(width: 10),
          Expanded(child: Text(message)),
        ],
      ),
      duration: Duration(seconds: error || actionLabel != null ? 5 : 3),
      action: actionLabel == null ? null : SnackBarAction(label: actionLabel, onPressed: onAction ?? () {}),
    ),
  );
}

/// Small "i" button that explains a field (B8: "an i button where guidance helps").
class InfoButton extends StatelessWidget {
  const InfoButton({super.key, required this.title, required this.message, this.size = 20});

  final String title;
  final String message;
  final double size;

  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: 'More information',
        visualDensity: VisualDensity.compact,
        icon: Icon(LucideIcons.info, size: size, color: context.palette.mutedText),
        onPressed: () => showDialog<void>(
          context: context,
          builder: (c) => AlertDialog(
            title: Text(title),
            content: Text(message),
            actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Got it'))],
          ),
        ),
      );
}

/// Label above a field, with an optional info button.
class FieldLabel extends StatelessWidget {
  const FieldLabel(this.text, {super.key, this.info, this.trailing, this.error = false});

  final String text;
  final String? info;
  final Widget? trailing;

  /// CR-09.6.4: a field with a problem gets a red label.
  final bool error;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 4, left: 2),
        child: Row(
          children: [
            // flex 20 against the spacer's 1: a long label uses the row's
            // width before it wraps (a plain Flexible split it in half).
            Flexible(
              flex: 20,
              child: Text(
                text,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: error ? Theme.of(context).colorScheme.error : context.palette.text,
                ),
              ),
            ),
            if (info != null) InfoButton(title: text, message: info!, size: 18),
            const Spacer(),
            ?trailing,
          ],
        ),
      );
}

/// Text field with a label above, a light example inside and an optional
/// info button (B8).
class AppTextField extends StatefulWidget {
  const AppTextField({
    super.key,
    required this.controller,
    required this.label,
    this.hint,
    this.info,
    this.obscure = false,
    this.keyboardType,
    this.textInputAction,
    this.maxLines = 1,
    this.minLines,
    this.maxLength,
    this.validator,
    this.onChanged,
    this.onSubmitted,
    this.enabled = true,
    this.autofillHints,
    this.prefixIcon,
    this.showCounter = false,
    this.textCapitalization = TextCapitalization.none,
    this.errorText,
    this.focusNode,
    this.suffix,
    this.helper,
  });

  final TextEditingController controller;

  /// A muted line under the field (guide v2, section 8).
  final String? helper;

  /// A button at the end of the field (not with [obscure]).
  final Widget? suffix;
  final String label;
  final String? hint;
  final String? info;
  final bool obscure;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final int maxLines;
  final int? minLines;
  final int? maxLength;
  final String? Function(String?)? validator;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final bool enabled;
  final Iterable<String>? autofillHints;
  final IconData? prefixIcon;
  final bool showCounter;
  final TextCapitalization textCapitalization;

  /// A problem found outside the field's own validator (form checks or a
  /// server error, CR-09.6.4 / CR-09.6.9).
  final String? errorText;
  final FocusNode? focusNode;

  @override
  State<AppTextField> createState() => _AppTextFieldState();
}

class _AppTextFieldState extends State<AppTextField> {
  late bool _hidden = widget.obscure;

  @override
  Widget build(BuildContext context) {
    final muted = context.palette.mutedText;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FieldLabel(widget.label, info: widget.info, error: widget.errorText != null),
        TextFormField(
          controller: widget.controller,
          focusNode: widget.focusNode,
          obscureText: widget.obscure && _hidden,
          keyboardType: widget.keyboardType,
          textInputAction: widget.textInputAction,
          maxLines: widget.obscure ? 1 : widget.maxLines,
          minLines: widget.obscure ? null : widget.minLines,
          maxLength: widget.maxLength,
          validator: widget.validator,
          onChanged: widget.onChanged,
          onFieldSubmitted: widget.onSubmitted,
          enabled: widget.enabled,
          autofillHints: widget.autofillHints,
          textCapitalization: widget.textCapitalization,
          decoration: InputDecoration(
            hintText: widget.hint,
            helperText: widget.helper,
            helperMaxLines: 3,
            errorText: widget.errorText,
            errorMaxLines: 3,
            counterText: widget.showCounter ? null : '',
            prefixIcon: widget.prefixIcon == null ? null : Icon(widget.prefixIcon, size: 20),
            suffixIcon: widget.obscure
                ? IconButton(
                    tooltip: _hidden ? 'Show password' : 'Hide password',
                    icon: Icon(_hidden ? LucideIcons.eyeOff : LucideIcons.eye, size: 20, color: muted),
                    onPressed: () => setState(() => _hidden = !_hidden),
                  )
                : widget.suffix,
          ),
        ),
      ],
    );
  }
}

/// A "primary" button that shows a spinner while [busy].
class BusyButton extends StatelessWidget {
  const BusyButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.busy = false,
    this.icon,
    this.outlined = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool busy;
  final IconData? icon;
  final bool outlined;

  @override
  Widget build(BuildContext context) {
    final child = busy
        ? ButtonSpinnerSmall(color: outlined ? Theme.of(context).colorScheme.primary : null)
        : Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[Icon(icon, size: 20), const SizedBox(width: 8)],
              Flexible(child: Text(label, overflow: TextOverflow.ellipsis)),
            ],
          );
    final action = busy ? null : onPressed;
    return outlined
        ? OutlinedButton(onPressed: action, child: child)
        : ElevatedButton(onPressed: action, child: child);
  }
}

class ButtonSpinnerSmall extends StatelessWidget {
  const ButtonSpinnerSmall({super.key, this.color});

  final Color? color;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 20,
        height: 20,
        child: CircularProgressIndicator(
          strokeWidth: 2.4,
          color: color ?? Theme.of(context).colorScheme.onPrimary,
        ),
      );
}

/// Empty-state "illustration": layered circles with an icon, a title and a hint.
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.action,
  });

  final IconData icon;
  final String title;
  final String? message;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: EmptyStateBox(icon: icon, title: title, message: message, action: action),
          ),
        ),
      );
}

/// Error panel with a retry button.
class ErrorRetry extends StatelessWidget {
  const ErrorRetry({super.key, required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: FrostedCard(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconTile(icon: LucideIcons.cloudOff, tone: context.palette.danger, size: 46),
                  const SizedBox(height: 12),
                  const Text('Could not load', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 6),
                  Text(message, textAlign: TextAlign.center, style: TextStyle(color: context.palette.mutedText, height: 1.4)),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: 180,
                    child: OutlinedButton.icon(
                      onPressed: onRetry,
                      icon: const Icon(LucideIcons.refreshCw, size: 18),
                      label: const Text('Try again'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
}

/// Card with a title used to group settings and form sections.
class SectionCard extends StatelessWidget {
  const SectionCard({super.key, this.title, required this.children, this.padding});

  final String? title;
  final List<Widget> children;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) => FrostedCard(
        padding: padding ?? const EdgeInsets.symmetric(vertical: 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (title != null) Overline(title!, padding: const EdgeInsets.fromLTRB(16, 10, 16, 4)),
            ...children,
          ],
        ),
      );
}

/// Confirmation dialog. With [typeToConfirm], the person must type that word.
Future<bool> confirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = 'Confirm',
  String cancelLabel = 'Cancel',
  bool destructive = false,
  String? typeToConfirm,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (_) => _ConfirmDialog(
      title: title,
      message: message,
      confirmLabel: confirmLabel,
      cancelLabel: cancelLabel,
      destructive: destructive,
      typeToConfirm: typeToConfirm,
    ),
  );
  return result ?? false;
}

/// CR-22.5.2: every dialog with a text field is its own widget and owns its
/// controller, so the field is never used after the controller is disposed
/// while the dialog is still closing.
class _ConfirmDialog extends StatefulWidget {
  const _ConfirmDialog({
    required this.title,
    required this.message,
    required this.confirmLabel,
    required this.destructive,
    this.cancelLabel = 'Cancel',
    this.typeToConfirm,
  });

  final String title;
  final String message;
  final String confirmLabel;
  final String cancelLabel;
  final bool destructive;
  final String? typeToConfirm;

  @override
  State<_ConfirmDialog> createState() => _ConfirmDialogState();
}

class _ConfirmDialogState extends State<_ConfirmDialog> {
  final _c = TextEditingController();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final word = widget.typeToConfirm;
    final ok = word == null || _c.text.trim().toLowerCase() == word.toLowerCase();
    return AlertDialog(
      title: Text(widget.title),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.message),
          if (word != null) ...[
            const SizedBox(height: 14),
            Text('Type "$word" to confirm:', style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            TextField(
              controller: _c,
              autofocus: true,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(hintText: word),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: Text(widget.cancelLabel)),
        // CR-24.1.4: the action is a filled button; red when destructive.
        FilledButton(
          onPressed: ok
              ? () {
                  if (widget.destructive) Haptics.heavy();
                  Navigator.pop(context, true);
                }
              : null,
          style: widget.destructive ? solidButton(AppColors.rose) : null,
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}

/// A dialog with one text field (names, reasons, mobile numbers…). Returns
/// the trimmed text, or null when cancelled. With [onSubmit] the action runs
/// first: while it runs the button shows a spinner, and its error is shown
/// under the field instead of closing the dialog (CR-09.6.4).
Future<String?> showTextPrompt(
  BuildContext context, {
  required String title,
  String? message,
  String? label,
  String? hint,
  String initial = '',
  String actionLabel = 'Save',
  String cancelLabel = 'Cancel',
  int? maxLength,
  int maxLines = 1,
  TextInputType? keyboardType,
  List<TextInputFormatter>? inputFormatters,
  TextCapitalization capitalization = TextCapitalization.none,
  String? Function(String?)? validator,
  Future<void> Function(String value)? onSubmit,
}) =>
    showDialog<String>(
      context: context,
      builder: (_) => TextPromptDialog(
        title: title,
        message: message,
        label: label,
        hint: hint,
        initial: initial,
        actionLabel: actionLabel,
        cancelLabel: cancelLabel,
        maxLength: maxLength,
        maxLines: maxLines,
        keyboardType: keyboardType,
        inputFormatters: inputFormatters,
        capitalization: capitalization,
        validator: validator,
        onSubmit: onSubmit,
      ),
    );

class TextPromptDialog extends StatefulWidget {
  const TextPromptDialog({
    super.key,
    required this.title,
    this.message,
    this.label,
    this.hint,
    this.initial = '',
    this.actionLabel = 'Save',
    this.cancelLabel = 'Cancel',
    this.maxLength,
    this.maxLines = 1,
    this.keyboardType,
    this.inputFormatters,
    this.capitalization = TextCapitalization.none,
    this.validator,
    this.onSubmit,
  });

  final String title;
  final String? message;
  final String? label;
  final String? hint;
  final String initial;
  final String actionLabel;
  final String cancelLabel;
  final int? maxLength;
  final int maxLines;
  final TextInputType? keyboardType;
  final List<TextInputFormatter>? inputFormatters;
  final TextCapitalization capitalization;
  final String? Function(String?)? validator;
  final Future<void> Function(String value)? onSubmit;

  @override
  State<TextPromptDialog> createState() => _TextPromptDialogState();
}

class _TextPromptDialogState extends State<TextPromptDialog> {
  late final _c = TextEditingController(text: widget.initial);
  final _key = GlobalKey<FormState>();
  bool _busy = false;
  String? _serverError;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() => _serverError = null);
    if (!(_key.currentState?.validate() ?? true)) {
      Haptics.error();
      return;
    }
    final value = _c.text.trim();
    final action = widget.onSubmit;
    if (action != null) {
      setState(() => _busy = true);
      try {
        await action(value);
      } catch (e) {
        if (!mounted) return;
        Haptics.error();
        setState(() {
          _busy = false;
          _serverError = AppException.from(e).message;
        });
        return;
      }
    }
    if (mounted) Navigator.pop(context, value);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.title),
        scrollable: true,
        content: Form(
          key: _key,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (widget.message != null) ...[Text(widget.message!), const SizedBox(height: 12)],
              TextFormField(
                controller: _c,
                autofocus: true,
                enabled: !_busy,
                maxLength: widget.maxLength,
                maxLines: widget.maxLines,
                keyboardType: widget.keyboardType,
                inputFormatters: widget.inputFormatters,
                textCapitalization: widget.capitalization,
                decoration: InputDecoration(
                  labelText: widget.label,
                  hintText: widget.hint,
                  errorText: _serverError,
                  errorMaxLines: 3,
                ),
                validator: widget.validator,
                onFieldSubmitted: widget.maxLines == 1 ? (_) => _submit() : null,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: _busy ? null : () => Navigator.pop(context), child: Text(widget.cancelLabel)),
          TextButton(
            onPressed: _busy ? null : _submit,
            child: _busy ? ButtonSpinnerSmall(color: Theme.of(context).colorScheme.primary) : Text(widget.actionLabel),
          ),
        ],
      );
}

/// Thin banner shown at the top of lists when there is no internet (R1.6).
class OfflineBanner extends StatelessWidget {
  const OfflineBanner({super.key});

  @override
  Widget build(BuildContext context) => Semantics(
        liveRegion: true,
        child: Container(
          width: double.infinity,
          color: context.palette.warning.bg,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
          child: Row(
            children: [
              Icon(LucideIcons.cloudOff, color: context.palette.warning.fg, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'You are offline — showing the last loaded data',
                  style: TextStyle(color: context.palette.warning.fg, fontSize: 13, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ),
      );
}
