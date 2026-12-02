import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/config/app_constants.dart';
import '../../core/errors/app_exception.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/haptics.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/ds.dart';
import '../../core/widgets/gradient_scaffold.dart';

/// Six-digit email code (R2.4): valid 10 minutes, 5 attempts, "Resend"
/// after 60 seconds. Used by registration and forgot password.
class OtpScreen extends StatefulWidget {
  const OtpScreen({
    super.key,
    required this.email,
    required this.title,
    required this.onVerify,
    required this.onResend,
    this.demoHint,
  });

  final String email;
  final String title;

  /// Throws [AppException] when the code is wrong.
  final Future<void> Function(String code) onVerify;
  final Future<void> Function() onResend;
  final String? demoHint;

  @override
  State<OtpScreen> createState() => _OtpScreenState();
}

class _OtpScreenState extends State<OtpScreen> {
  final _code = TextEditingController();
  final _focus = FocusNode();
  Timer? _timer;
  int _seconds = AppRules.otpResendSeconds;
  int _failures = 0;
  bool _busy = false;
  String? _error;

  bool get _locked => _failures >= AppRules.otpMaxAttempts;

  @override
  void initState() {
    super.initState();
    _startTimer();
    _focus.addListener(() => setState(() {}));
  }

  void _startTimer() {
    _timer?.cancel();
    setState(() => _seconds = AppRules.otpResendSeconds);
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return;
      setState(() => _seconds--);
      if (_seconds <= 0) t.cancel();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _code.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _verify() async {
    final code = _code.text.trim();
    if (!RegExp(r'^[0-9]{6}$').hasMatch(code)) {
      setState(() => _error = 'Enter the 6-digit code from the email');
      Haptics.error();
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onVerify(code);
    } on AppException catch (e) {
      if (!mounted) return;
      Haptics.error();
      setState(() {
        _failures++;
        _error = _locked
            ? 'Too many wrong codes. Tap "Send a new code".'
            : '${e.message} (${AppRules.otpMaxAttempts - _failures} attempts left)';
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _resend() async {
    setState(() => _busy = true);
    try {
      await widget.onResend();
      if (!mounted) return;
      _code.clear();
      setState(() {
        _failures = 0;
        _error = null;
      });
      _startTimer();
      showSnack(context, 'A new code was sent to ${widget.email}.', success: true);
    } on AppException catch (e) {
      if (mounted) showSnack(context, e.message, error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final digits = _code.text;
    return GradientScaffold(
      title: widget.title,
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const StepProgress(step: 2, label: 'Enter the code'),
            const SizedBox(height: 28),
            const Center(child: GradientIconTile(icon: LucideIcons.mail, size: 64)),
            const SizedBox(height: 16),
            const Text('Check your email',
                textAlign: TextAlign.center, style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
            const SizedBox(height: 6),
            Text.rich(
              TextSpan(
                text: 'We sent a 6-digit code to\n',
                children: [
                  TextSpan(text: widget.email, style: TextStyle(fontWeight: FontWeight.w800, color: p.text)),
                ],
              ),
              textAlign: TextAlign.center,
              style: TextStyle(color: p.mutedText, height: 1.45, fontSize: 14.5),
            ),
            if (widget.demoHint != null) ...[
              const SizedBox(height: 10),
              Text(widget.demoHint!, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w700)),
            ],
            const SizedBox(height: 24),
            // Six code boxes drawn over one real (invisible) field, so paste,
            // the phone's code autofill and screen readers keep working.
            SizedBox(
              height: 58,
              child: Stack(
                children: [
                  Row(
                    children: [
                      for (var i = 0; i < 6; i++) ...[
                        Expanded(
                          child: _CodeBox(
                            digit: i < digits.length ? digits[i] : '',
                            active: _focus.hasFocus && !_locked && i == (digits.length < 6 ? digits.length : 5),
                            error: _error != null,
                          ),
                        ),
                        if (i < 5) const SizedBox(width: 8),
                      ],
                    ],
                  ),
                  Positioned.fill(
                    child: Opacity(
                      opacity: 0.011,
                      child: TextField(
                        controller: _code,
                        focusNode: _focus,
                        autofocus: true,
                        enabled: !_locked,
                        keyboardType: TextInputType.number,
                        maxLength: 6,
                        showCursor: false,
                        enableInteractiveSelection: false,
                        autofillHints: const [AutofillHints.oneTimeCode],
                        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                        decoration: const InputDecoration(
                          counterText: '',
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          disabledBorder: InputBorder.none,
                          filled: false,
                          semanticCounterText: '',
                          labelText: '6-digit code',
                        ),
                        onChanged: (v) {
                          setState(() => _error = null);
                          if (v.length == 6 && !_busy) _verify();
                        },
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(LucideIcons.circleAlert, size: 16, color: p.errorText),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(_error!,
                        style: TextStyle(color: p.errorText, fontSize: 13, fontWeight: FontWeight.w600)),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 22),
            BusyButton(
              label: 'Verify',
              icon: LucideIcons.badgeCheck,
              busy: _busy,
              onPressed: _locked ? null : _verify,
            ),
            const SizedBox(height: 10),
            TextButton(
              onPressed: (_seconds > 0 || _busy) ? null : _resend,
              child: Text(_seconds > 0 ? 'Send a new code in $_seconds s' : 'Send a new code'),
            ),
            Wrap(
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('Wrong email?', style: TextStyle(color: p.mutedText)),
                TextButton(onPressed: () => Navigator.of(context).maybePop(), child: const Text('Change it')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _CodeBox extends StatelessWidget {
  const _CodeBox({required this.digit, required this.active, required this.error});

  final String digit;
  final bool active;
  final bool error;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final color = error ? p.errorText : (active ? p.link : p.fieldBorder);
    return ExcludeSemantics(
      child: Container(
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: p.fieldFill,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: color, width: active || error ? 2 : 1.5),
        ),
        child: Text(digit, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
      ),
    );
  }
}
