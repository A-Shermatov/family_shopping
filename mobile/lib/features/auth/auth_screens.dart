import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api/api_error.dart';
import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/gender_picker.dart';
import '../circles/circles_data.dart';
import '../settings/server_sheet.dart';
import 'auth_controller.dart';

class _AuthLayout extends StatelessWidget {
  const _AuthLayout({required this.title, required this.subtitle, required this.children, this.showBack = false});

  final String title;
  final String subtitle;
  final List<Widget> children;
  final bool showBack;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Scaffold(
      appBar: showBack ? AppBar() : null,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(color: c.acc, borderRadius: BorderRadius.circular(context.shape.cardLike(18))),
              child: Icon(Icons.receipt_long_outlined, color: c.accFg, size: 28),
            ),
            const SizedBox(height: 20),
            Text(title, style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800, letterSpacing: -.4)),
            const SizedBox(height: 6),
            Text(subtitle, style: TextStyle(color: c.muted, fontSize: 15)),
            const SizedBox(height: 24),
            ...children,
          ],
        ),
      ),
    );
  }
}

class PhoneField extends StatelessWidget {
  const PhoneField({super.key, required this.controller, this.enabled = true});

  final TextEditingController controller;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      enabled: enabled,
      keyboardType: TextInputType.phone,
      autofillHints: const [AutofillHints.telephoneNumber],
      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9+ ()-]'))],
      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
      decoration: const InputDecoration(labelText: 'Номер телефона', hintText: '90 123 45 67', prefixText: '+992 '),
    );
  }
}

String _phoneForApi(String input) {
  final digits = input.trim();
  if (digits.startsWith('+')) return digits;
  return '+992 $digits';
}

/// Why a repeated password can't be accepted, or null when it is fine.
String? passwordRepeatError(String password, String repeat) {
  if (repeat.isEmpty) return 'Повторите пароль';
  if (password != repeat) return 'Пароли не совпадают';
  return null;
}

class PasswordField extends StatefulWidget {
  const PasswordField({
    super.key,
    required this.controller,
    this.label = 'Пароль',
    this.newPassword = false,
    this.showHelper = true,
    this.errorText,
  });

  final TextEditingController controller;
  final String label;
  final bool newPassword;
  final bool showHelper;
  final String? errorText;

  @override
  State<PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<PasswordField> {
  bool _hidden = true;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: widget.controller,
      obscureText: _hidden,
      autofillHints: [widget.newPassword ? AutofillHints.newPassword : AutofillHints.password],
      decoration: InputDecoration(
        labelText: widget.label,
        helperText: widget.newPassword && widget.showHelper ? 'Не короче 8 символов' : null,
        errorText: widget.errorText,
        suffixIcon: IconButton(
          tooltip: _hidden ? 'Показать пароль' : 'Скрыть пароль',
          icon: Icon(_hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined),
          onPressed: () => setState(() => _hidden = !_hidden),
        ),
      ),
    );
  }
}

// --- login -------------------------------------------------------------------

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _phone = TextEditingController();
  final _password = TextEditingController();

  @override
  void dispose() {
    _phone.dispose();
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _AuthLayout(
      title: 'Вход',
      subtitle: 'Общий список покупок для вашей семьи',
      children: [
        AutofillGroup(
          child: Column(
            children: [
              PhoneField(controller: _phone),
              const SizedBox(height: 12),
              PasswordField(controller: _password),
            ],
          ),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(onPressed: () => context.push('/auth/reset'), child: const Text('Забыли пароль?')),
        ),
        const SizedBox(height: 8),
        BusyButton(
          label: 'Войти',
          onPressed: () => ref.read(authControllerProvider.notifier).login(_phoneForApi(_phone.text), _password.text),
        ),
        const SizedBox(height: 16),
        Center(
          child: TextButton(onPressed: () => context.push('/auth/register'), child: const Text('Нет аккаунта? Зарегистрироваться')),
        ),
        const SizedBox(height: 24),
        const ServerRow(),
      ],
    );
  }
}

// --- registration ------------------------------------------------------------

class RegisterScreen extends ConsumerStatefulWidget {
  const RegisterScreen({super.key});

  @override
  ConsumerState<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends ConsumerState<RegisterScreen> {
  final _phone = TextEditingController();
  final _code = TextEditingController();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _password2 = TextEditingController();
  String? _sentTo;
  String? _gender;

  @override
  void dispose() {
    for (final c in [_phone, _code, _name, _email, _password, _password2]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Shown under «Повторите пароль» once it can no longer match (not while it is still being typed).
  String? get _repeatHint {
    final repeat = _password2.text;
    if (repeat.isEmpty || (repeat.length < _password.text.length && _password.text.startsWith(repeat))) return null;
    return passwordRepeatError(_password.text, repeat);
  }

  /// Both password fields must match before we ask the server.
  void _checkPasswords() {
    final error = passwordRepeatError(_password.text, _password2.text);
    if (error != null) throw ApiError('validation', error);
  }

  Future<void> _sendCode() async {
    final phone = await ref.read(authControllerProvider.notifier).requestCode(_phoneForApi(_phone.text), register: true);
    setState(() => _sentTo = phone);
  }

  List<Widget> _profileFields() => [
        TextField(
          controller: _name,
          textCapitalization: TextCapitalization.words,
          autofillHints: const [AutofillHints.name],
          decoration: const InputDecoration(labelText: 'Как вас зовут'),
        ),
        const SizedBox(height: 12),
        GenderPicker(value: _gender, onChanged: (g) => setState(() => _gender = g)),
        const SizedBox(height: 12),
        PasswordField(controller: _password, label: 'Придумайте пароль', newPassword: true),
        const SizedBox(height: 12),
        ListenableBuilder(
          listenable: Listenable.merge([_password, _password2]),
          builder: (context, _) => PasswordField(
            key: const ValueKey('password-repeat'),
            controller: _password2,
            label: 'Повторите пароль',
            newPassword: true,
            showHelper: false,
            errorText: _repeatHint,
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _email,
          keyboardType: TextInputType.emailAddress,
          autofillHints: const [AutofillHints.email],
          decoration: const InputDecoration(labelText: 'Email (необязательно)'),
        ),
        const SizedBox(height: 20),
      ];

  @override
  Widget build(BuildContext context) {
    final config = ref.watch(authConfigProvider);
    if (config.isLoading && !config.hasValue) {
      return const Scaffold(body: LoadingView());
    }
    if (config.hasError && !config.hasValue) {
      return Scaffold(
        appBar: AppBar(),
        body: ErrorView(error: config.error!, onRetry: () => ref.invalidate(authConfigProvider)),
      );
    }

    // No SMS gateway yet: one screen, no code.
    if (!config.value!.phoneVerification) {
      return _AuthLayout(
        showBack: true,
        title: 'Регистрация',
        subtitle: 'Номер телефона будет вашим логином',
        children: [
          PhoneField(controller: _phone),
          const SizedBox(height: 12),
          ..._profileFields(),
          BusyButton(
            label: 'Создать аккаунт',
            onPressed: () {
              _checkPasswords();
              return ref.read(authControllerProvider.notifier).register(
                  phone: _phoneForApi(_phone.text),
                  name: _name.text.trim(),
                  password: _password.text,
                  email: _email.text.trim(),
                  gender: _gender,
                );
            },
          ),
        ],
      );
    }

    final sent = _sentTo;
    if (sent == null) {
      return _AuthLayout(
        showBack: true,
        title: 'Регистрация',
        subtitle: 'Пришлём SMS с кодом на этот номер',
        children: [
          PhoneField(controller: _phone),
          const SizedBox(height: 20),
          BusyButton(label: 'Получить код', onPressed: _sendCode),
        ],
      );
    }
    return _AuthLayout(
      showBack: true,
      title: 'Почти готово',
      subtitle: 'Код отправлен на ${formatPhone(sent)}',
      children: [
        CodeField(controller: _code, onResend: _sendCode),
        const SizedBox(height: 12),
        ..._profileFields(),
        BusyButton(
          label: 'Создать аккаунт',
          onPressed: () {
            _checkPasswords();
            return ref.read(authControllerProvider.notifier).register(
                phone: sent,
                code: _code.text.trim(),
                name: _name.text.trim(),
                password: _password.text,
                email: _email.text.trim(),
                gender: _gender,
              );
          },
        ),
      ],
    );
  }
}

/// 6-digit code input with a resend countdown.
class CodeField extends StatefulWidget {
  const CodeField({super.key, required this.controller, required this.onResend, this.seconds = 60});

  final TextEditingController controller;
  final Future<void> Function() onResend;
  final int seconds;

  @override
  State<CodeField> createState() => _CodeFieldState();
}

class _CodeFieldState extends State<CodeField> {
  Timer? _timer;
  late int _left = widget.seconds;

  @override
  void initState() {
    super.initState();
    _start();
  }

  void _start() {
    _timer?.cancel();
    _left = widget.seconds;
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      setState(() => _left--);
      if (_left <= 0) t.cancel();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: widget.controller,
          keyboardType: TextInputType.number,
          autofillHints: const [AutofillHints.oneTimeCode],
          maxLength: 6,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, letterSpacing: 8),
          decoration: const InputDecoration(labelText: 'Код из SMS', counterText: ''),
        ),
        TextButton(
          onPressed: _left > 0
              ? null
              : () async {
                  try {
                    await widget.onResend();
                    _start();
                  } catch (e) {
                    showError(e);
                  }
                },
          child: Text(_left > 0 ? 'Отправить ещё раз через $_left с' : 'Отправить код ещё раз'),
        ),
      ],
    );
  }
}

// --- password reset ----------------------------------------------------------

class ResetPasswordScreen extends ConsumerStatefulWidget {
  const ResetPasswordScreen({super.key});

  @override
  ConsumerState<ResetPasswordScreen> createState() => _ResetPasswordScreenState();
}

class _ResetPasswordScreenState extends ConsumerState<ResetPasswordScreen> {
  final _phone = TextEditingController();
  final _code = TextEditingController();
  final _password = TextEditingController();
  String? _sentTo;

  @override
  void dispose() {
    _phone.dispose();
    _code.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _sendCode() async {
    final phone = await ref.read(authControllerProvider.notifier).requestCode(_phoneForApi(_phone.text), register: false);
    setState(() => _sentTo = phone);
  }

  @override
  Widget build(BuildContext context) {
    final smsAvailable = ref.watch(authConfigProvider).valueOrNull?.smsAvailable ?? true;
    if (!smsAvailable) {
      final c = context.colors;
      return _AuthLayout(
        showBack: true,
        title: 'Забыли пароль?',
        subtitle: 'Восстановление по SMS пока не подключено',
        children: [
          CardBox(
            color: c.accSoft,
            child: Text(
              'Попросите администратора выдать вам временный пароль. Войдите с ним и смените пароль '
              'в «Профиль и настройки» → «Сменить пароль».',
              style: TextStyle(color: c.accInk, fontWeight: FontWeight.w600, height: 1.4),
            ),
          ),
          const SizedBox(height: 20),
          FilledButton(onPressed: () => context.pop(), child: const Text('Понятно')),
        ],
      );
    }
    final sent = _sentTo;
    return _AuthLayout(
      showBack: true,
      title: 'Новый пароль',
      subtitle: sent == null ? 'Пришлём код на номер, с которым вы регистрировались' : 'Код отправлен на ${formatPhone(sent)}',
      children: sent == null
          ? [
              PhoneField(controller: _phone),
              const SizedBox(height: 20),
              BusyButton(label: 'Получить код', onPressed: _sendCode),
            ]
          : [
              CodeField(controller: _code, onResend: _sendCode),
              const SizedBox(height: 12),
              PasswordField(controller: _password, label: 'Новый пароль', newPassword: true),
              const SizedBox(height: 20),
              BusyButton(
                label: 'Сохранить и войти',
                onPressed: () => ref.read(authControllerProvider.notifier).resetPassword(
                      phone: sent,
                      code: _code.text.trim(),
                      newPassword: _password.text,
                    ),
              ),
            ],
    );
  }
}

class SplashScreen extends ConsumerWidget {
  const SplashScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authControllerProvider);
    final circles = ref.watch(circlesProvider);
    Object? error;
    VoidCallback? retry;
    if (auth.hasError && !auth.hasValue) {
      error = auth.error;
      retry = () => ref.read(authControllerProvider.notifier).retry();
    } else if (circles.hasError && !circles.hasValue) {
      error = circles.error;
      retry = () => ref.invalidate(circlesProvider);
    }
    if (error == null) return const Scaffold(body: LoadingView());

    // Can't reach the server: let the user fix the address (or sign out)
    // right here instead of being stuck on a retry button.
    final c = context.colors;
    final server = ServerUrlNotifier.display(ref.watch(serverUrlProvider));
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Icon(Icons.cloud_off_rounded, size: 48, color: c.muted),
                const SizedBox(height: 16),
                Text(
                  ApiError.from(error).message,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 8),
                Text('Сервер: $server', textAlign: TextAlign.center, style: TextStyle(color: c.muted)),
                const SizedBox(height: 24),
                FilledButton(onPressed: retry, child: const Text('Повторить')),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                  onPressed: () => showServerSheet(context, ref),
                  icon: const Icon(Icons.dns_outlined),
                  label: const Text('Сменить сервер'),
                ),
                const SizedBox(height: 4),
                TextButton(
                  onPressed: () => ref.read(authControllerProvider.notifier).forgetLocalSession(),
                  child: const Text('Выйти из аккаунта на этом телефоне'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
