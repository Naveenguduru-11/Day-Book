import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/app_controller.dart';
import 'shared.dart';

class AuthScreen extends ConsumerStatefulWidget {
  const AuthScreen({super.key});
  @override
  ConsumerState<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends ConsumerState<AuthScreen> {
  String mode = 'login';
  String? error;
  bool busy = false;
  bool obscured = true;
  final name = TextEditingController();
  final email = TextEditingController();
  final password = TextEditingController();
  final token = TextEditingController();
  final form = GlobalKey<FormState>();
  @override
  void dispose() {
    name.dispose();
    email.dispose();
    password.dispose();
    token.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    if (!form.currentState!.validate()) return;
    setState(() {
      busy = true;
      error = null;
    });
    final app = ref.read(appProvider);
    try {
      if (mode == 'register') {
        await app.register(name.text.trim(), email.text.trim(), password.text);
      } else if (mode == 'forgot') {
        await app.forgotPassword(email.text.trim());
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'If this email is registered, a password reset link has been sent.',
              ),
            ),
          );
          setState(() => mode = 'reset');
        }
      } else if (mode == 'reset') {
        await app.resetPassword(token.text.trim(), password.text);
        if (mounted) {
          setState(() => mode = 'login');
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Password updated. Sign in to continue.'),
            ),
          );
        }
      } else {
        await app.login(email.text.trim(), password.text);
      }
    } catch (e) {
      if (mounted)
        setState(() => error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final register = mode == 'register';
    final forgot = mode == 'forgot';
    final reset = mode == 'reset';
    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder:
              (context, c) => Row(
                children: [
                  if (c.maxWidth > 920)
                    Expanded(
                      child: Container(
                        color: const Color(0xffe9efe6),
                        padding: const EdgeInsets.all(64),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Row(
                              children: [
                                Icon(
                                  Icons.check_circle_outline,
                                  color: green,
                                  size: 30,
                                ),
                                SizedBox(width: 10),
                                Text(
                                  'daybook',
                                  style: TextStyle(
                                    fontSize: 25,
                                    color: green,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: -1,
                                  ),
                                ),
                              ],
                            ),
                            const Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'A little clarity.\nEvery day.',
                                  style: TextStyle(
                                    fontSize: 48,
                                    height: 1.15,
                                    letterSpacing: -1.8,
                                    color: Color(0xff213c2d),
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                SizedBox(height: 24),
                                Text(
                                  'Plan your day, record your spending,\nand make room for what matters.',
                                  style: TextStyle(
                                    fontSize: 17,
                                    color: Color(0xff597060),
                                    height: 1.6,
                                  ),
                                ),
                                SizedBox(height: 40),
                                Divider(color: Color(0xffcbd6c6)),
                                SizedBox(height: 24),
                                _AuthFeature(
                                  Icons.checklist_rounded,
                                  'Your tasks and spending, together',
                                ),
                                SizedBox(height: 18),
                                _AuthFeature(
                                  Icons.insights_outlined,
                                  'Useful insights from your own records',
                                ),
                                SizedBox(height: 18),
                                _AuthFeature(
                                  Icons.lock_outline,
                                  'A private space for your everyday life',
                                ),
                              ],
                            ),
                            const Text(
                              'Plan → Do → Record → Understand',
                              style: TextStyle(
                                color: Color(0xff597060),
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  Expanded(
                    child: Center(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(28),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 380),
                          child: AutofillGroup(
                            child: Form(
                              key: form,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  if (c.maxWidth <= 920)
                                    const Padding(
                                      padding: EdgeInsets.only(bottom: 40),
                                      child: Row(
                                        children: [
                                          Icon(
                                            Icons.check_circle_outline,
                                            color: green,
                                            size: 30,
                                          ),
                                          SizedBox(width: 10),
                                          Text(
                                            'daybook',
                                            style: TextStyle(
                                              fontSize: 25,
                                              fontWeight: FontWeight.w700,
                                              letterSpacing: -1,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  Text(
                                    register
                                        ? 'Make yourself at home'
                                        : forgot
                                        ? 'Reset your password'
                                        : reset
                                        ? 'Choose a new password'
                                        : 'Welcome back',
                                    style:
                                        Theme.of(
                                          context,
                                        ).textTheme.headlineLarge,
                                  ),
                                  const SizedBox(height: 10),
                                  Text(
                                    register
                                        ? 'Create your private daily planner. Financial setup is optional.'
                                        : forgot
                                        ? 'We’ll email you a secure reset link.'
                                        : reset
                                        ? 'Enter the token from your reset email.'
                                        : 'A clearer day starts here.',
                                    style:
                                        Theme.of(context).textTheme.bodyMedium,
                                  ),
                                  const SizedBox(height: 32),
                                  if (register)
                                    Padding(
                                      padding: const EdgeInsets.only(
                                        bottom: 16,
                                      ),
                                      child: TextFormField(
                                        controller: name,
                                        decoration: const InputDecoration(
                                          labelText: 'Your name',
                                        ),
                                        autofillHints: const [
                                          AutofillHints.name,
                                        ],
                                        validator:
                                            (s) =>
                                                (s ?? '').trim().isEmpty
                                                    ? 'Enter your name'
                                                    : null,
                                      ),
                                    ),
                                  if (!reset)
                                    TextFormField(
                                      controller: email,
                                      decoration: const InputDecoration(
                                        labelText: 'Email address',
                                      ),
                                      keyboardType: TextInputType.emailAddress,
                                      autofillHints: const [
                                        AutofillHints.email,
                                      ],
                                      validator:
                                          (s) =>
                                              !RegExp(
                                                    r'^\S+@\S+\.\S+$',
                                                  ).hasMatch(s ?? '')
                                                  ? 'Enter a valid email address'
                                                  : null,
                                    ),
                                  if (reset)
                                    TextFormField(
                                      controller: token,
                                      decoration: const InputDecoration(
                                        labelText: 'Reset token',
                                      ),
                                      validator:
                                          (s) =>
                                              (s ?? '').isEmpty
                                                  ? 'Enter the reset token'
                                                  : null,
                                    ),
                                  if (!forgot)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 16),
                                      child: TextFormField(
                                        controller: password,
                                        obscureText: obscured,
                                        autofillHints: [
                                          register || reset
                                              ? AutofillHints.newPassword
                                              : AutofillHints.password,
                                        ],
                                        onFieldSubmitted:
                                            (_) => busy ? null : submit(),
                                        decoration: InputDecoration(
                                          labelText: 'Password',
                                          helperText:
                                              register || reset
                                                  ? 'At least 12 characters'
                                                  : null,
                                          suffixIcon: IconButton(
                                            tooltip:
                                                obscured
                                                    ? 'Show password'
                                                    : 'Hide password',
                                            onPressed:
                                                () => setState(
                                                  () => obscured = !obscured,
                                                ),
                                            icon: Icon(
                                              obscured
                                                  ? Icons.visibility_outlined
                                                  : Icons
                                                      .visibility_off_outlined,
                                            ),
                                          ),
                                        ),
                                        validator:
                                            (s) =>
                                                (s ?? '').length <
                                                        (register || reset
                                                            ? 12
                                                            : 1)
                                                    ? 'Enter ${register || reset ? 'at least 12 characters' : 'your password'}'
                                                    : null,
                                      ),
                                    ),
                                  if (mode == 'login')
                                    Align(
                                      alignment: Alignment.centerRight,
                                      child: TextButton(
                                        onPressed:
                                            () => setState(() {
                                              mode = 'forgot';
                                              error = null;
                                            }),
                                        child: const Text('Forgot password?'),
                                      ),
                                    ),
                                  if (error != null)
                                    Padding(
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 14,
                                      ),
                                      child: Text(
                                        error!,
                                        style: const TextStyle(color: red),
                                      ),
                                    ),
                                  const SizedBox(height: 18),
                                  FilledButton(
                                    onPressed: busy ? null : submit,
                                    child:
                                        busy
                                            ? const SizedBox(
                                              width: 20,
                                              height: 20,
                                              child: CircularProgressIndicator(
                                                strokeWidth: 2,
                                              ),
                                            )
                                            : Text(
                                              register
                                                  ? 'Create account'
                                                  : forgot
                                                  ? 'Send reset email'
                                                  : reset
                                                  ? 'Update password'
                                                  : 'Sign in',
                                            ),
                                  ),
                                  const SizedBox(height: 20),
                                  TextButton(
                                    onPressed:
                                        busy
                                            ? null
                                            : () => setState(() {
                                              mode =
                                                  mode == 'login'
                                                      ? 'register'
                                                      : 'login';
                                              error = null;
                                            }),
                                    child: Text(
                                      mode == 'login'
                                          ? 'New here? Create an account'
                                          : 'Back to sign in',
                                    ),
                                  ),
                                  const SizedBox(height: 30),
                                  Text(
                                    'Your money stays yours. Daybook only tracks what you record.',
                                    textAlign: TextAlign.center,
                                    style:
                                        Theme.of(context).textTheme.bodySmall,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
        ),
      ),
    );
  }
}

class _AuthFeature extends StatelessWidget {
  final IconData icon;
  final String label;
  const _AuthFeature(this.icon, this.label);
  @override
  Widget build(BuildContext context) => Row(
    children: [
      Icon(icon, size: 20, color: green),
      const SizedBox(width: 12),
      Expanded(
        child: Text(
          label,
          style: const TextStyle(color: Color(0xff395942), fontSize: 14),
        ),
      ),
    ],
  );
}
