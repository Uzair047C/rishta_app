import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/core.dart';

/// Email sign-in / sign-up form, with forgot-password and a post-signup
/// "verify your email" waiting screen.
class EmailAuthScreen extends ConsumerStatefulWidget {
  const EmailAuthScreen({super.key});

  @override
  ConsumerState<EmailAuthScreen> createState() => _EmailAuthScreenState();
}

class _EmailAuthScreenState extends ConsumerState<EmailAuthScreen> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _isSignUp = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });

    final auth = ref.read(authProvider.notifier);
    try {
      if (_isSignUp) {
        await auth.signUpWithEmail(_email.text.trim(), _password.text);
        // Waiting for the user to click the verification link, then auto
        // sign-in completes the normal /auth/firebase exchange.
        if (mounted) {
          await Navigator.of(context).pushReplacement(
            MaterialPageRoute(
              builder: (_) => VerifyEmailScreen(
                email: _email.text.trim(),
                password: _password.text,
              ),
            ),
          );
        }
      } else {
        await auth.signInWithEmail(_email.text.trim(), _password.text);
        // Navigation handled by AuthWrapper on auth-state change.
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString().replaceFirst('Exception: ', '');
          _busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Tokens.tanBase,
      appBar: AppBar(title: Text(_isSignUp ? 'Create account' : 'Sign in')),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(Tokens.spaceLg),
          children: [
            TextFormField(
              controller: _email,
              decoration: const InputDecoration(labelText: 'Email'),
              keyboardType: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.email],
              validator: (v) =>
                  v != null && v.contains('@') && v.contains('.') ? null : 'Enter a valid email',
            ),
            const SizedBox(height: Tokens.spaceMd),
            TextFormField(
              controller: _password,
              decoration: const InputDecoration(labelText: 'Password'),
              obscureText: true,
              autofillHints: const [AutofillHints.password],
              validator: (v) => v != null && v.length >= 6 ? null : 'Min 6 characters',
            ),
            const SizedBox(height: Tokens.spaceLg),
            FilledButton(
              onPressed: _busy ? null : _submit,
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
                backgroundColor: Tokens.pink,
              ),
              child: Text(_busy
                  ? 'Please wait…'
                  : _isSignUp
                      ? 'Create account'
                      : 'Sign in'),
            ),
            const SizedBox(height: Tokens.spaceMd),
            if (_error != null)
              Text(_error!, style: TextStyle(color: Colors.red.shade700), textAlign: TextAlign.center),
            const SizedBox(height: Tokens.spaceMd),
            TextButton(
              onPressed: _busy
                  ? null
                  : () => setState(() {
                        _isSignUp = !_isSignUp;
                        _error = null;
                      }),
              child: Text(_isSignUp
                  ? 'Already have an account? Sign in'
                  : 'New here? Create an account'),
            ),
            // Forgot password (sign-in only)
            if (!_isSignUp)
              TextButton(
                onPressed: _busy ? null : _showForgotPassword,
                child: const Text('Forgot password?'),
              ),
          ],
        ),
      ),
    );
  }

  /// Forgot-password dialog: email -> sendPasswordResetEmail.
  Future<void> _showForgotPassword() async {
    final emailCtrl = TextEditingController(text: _email.text);
    final formKey = GlobalKey<FormState>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Reset password'),
        content: Form(
          key: formKey,
          child: TextFormField(
            controller: emailCtrl,
            decoration: const InputDecoration(labelText: 'Email'),
            keyboardType: TextInputType.emailAddress,
            validator: (v) =>
                v != null && v.contains('@') && v.contains('.') ? null : 'Enter a valid email',
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              if (formKey.currentState!.validate()) Navigator.pop(ctx, true);
            },
            child: const Text('Send reset link'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await ref.read(authProvider.notifier).sendPasswordReset(emailCtrl.text.trim());
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Reset email sent. Check your inbox.')),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
      }
    }
  }
}

/// Post-signup waiting screen: poll emailVerified, then auto sign-in.
class VerifyEmailScreen extends ConsumerStatefulWidget {
  const VerifyEmailScreen({super.key, required this.email, required this.password});

  final String email;
  final String password;

  @override
  ConsumerState<VerifyEmailScreen> createState() => _VerifyEmailScreenState();
}

class _VerifyEmailScreenState extends ConsumerState<VerifyEmailScreen> {
  Timer? _timer;
  bool _signingIn = false;

  @override
  void initState() {
    super.initState();
    _poll();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _poll() async {
    _timer = Timer.periodic(const Duration(seconds: 3), (_) async {
      if (_signingIn) return;
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return;
      await user.reload();
      if (user.emailVerified && mounted) {
        _timer?.cancel();
        setState(() => _signingIn = true);
        // Verified — sign in (routes through the normal /auth/firebase exchange).
        // AuthWrapper navigates on auth-state change.
        try {
          await ref.read(authProvider.notifier).signInWithEmail(widget.email, widget.password);
        } catch (_) {
          if (mounted) setState(() => _signingIn = false);
        }
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Tokens.tanBase,
      appBar: AppBar(title: const Text('Verify your email')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(Tokens.spaceLg),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.mark_email_read_outlined, size: 64, color: Tokens.pink),
              const SizedBox(height: Tokens.spaceLg),
              Text(
                'We sent a verification link to\n${widget.email}',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyLarge,
              ),
              const SizedBox(height: Tokens.spaceLg),
              if (_signingIn)
                const CircularProgressIndicator(valueColor: AlwaysStoppedAnimation(Tokens.pink))
              else ...[
                Text('Waiting for you to click the link…',
                    style: Theme.of(context).textTheme.bodyMedium),
                const SizedBox(height: Tokens.spaceLg),
                TextButton(
                  onPressed: () async {
                    await FirebaseAuth.instance.currentUser?.sendEmailVerification();
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Verification email sent again.')),
                      );
                    }
                  },
                  child: const Text('Resend email'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
