import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show AuthException;

import '../app_scope.dart';
import 'settings_screen.dart';
import '../l10n.dart';

/// Prihlásenie a registrácia e-mailom a heslom.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _name = TextEditingController();
  bool _register = false;
  bool _busy = false;
  bool _hidePassword = true;
  bool _consent = false;
  String? _info;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    if (_register && !_consent) {
      setState(
        () => _error = tr(
          'Na registráciu potrebujeme tvoj súhlas s podmienkami a '
          'zásadami ochrany súkromia.',
        ),
      );
      return;
    }
    final repo = AppScope.of(context);
    setState(() {
      _busy = true;
      _error = null;
      _info = null;
    });
    try {
      if (_register) {
        final signedIn = await repo.signUp(
          email: _email.text.trim(),
          password: _password.text,
          name: _name.text.trim(),
        );
        if (!signedIn && mounted) {
          setState(() {
            _register = false;
            _info = tr(
              'Poslali sme ti e-mail. Potvrď registráciu kliknutím na odkaz '
              'a potom sa prihlás.',
            );
          });
        }
      } else {
        await repo.signIn(email: _email.text.trim(), password: _password.text);
      }
    } on AuthException catch (e) {
      if (mounted) setState(() => _error = _translate(e.message));
    } catch (e) {
      if (mounted) setState(() => _error = trf('Niečo sa pokazilo: {0}', [e]));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _translate(String msg) {
    final m = msg.toLowerCase();
    if (m.contains('invalid login')) return tr('Nesprávny e-mail alebo heslo.');
    if (m.contains('not confirmed')) {
      return tr('E-mail ešte nie je potvrdený. Klikni na odkaz v e-maile.');
    }
    if (m.contains('already registered')) {
      return tr('Tento e-mail je už zaregistrovaný. Prihlás sa.');
    }
    if (m.contains('rate limit')) {
      return tr('Príliš veľa pokusov. Skús to o chvíľu znova.');
    }
    return msg;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Scaffold(
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [scheme.primaryContainer, scheme.surface],
            stops: const [0, 0.55],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Form(
                  key: _form,
                  child: AutofillGroup(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 96,
                          height: 96,
                          decoration: BoxDecoration(
                            color: scheme.primary,
                            borderRadius: BorderRadius.circular(30),
                          ),
                          child: Icon(
                            Icons.set_meal,
                            size: 56,
                            color: scheme.onPrimary,
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text('Šupina', style: theme.textTheme.displaySmall),
                        const SizedBox(height: 8),
                        Text(
                          tr('Odfoť úlovok a zisti, kto už túto rybu chytil.'),
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodyLarge?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 32),
                        SizedBox(
                          width: double.infinity,
                          child: SegmentedButton<bool>(
                            segments: [
                              ButtonSegment(
                                value: false,
                                label: Text(tr('Prihlásenie')),
                              ),
                              ButtonSegment(
                                value: true,
                                label: Text(tr('Registrácia')),
                              ),
                            ],
                            selected: {_register},
                            onSelectionChanged: (v) => setState(() {
                              _register = v.first;
                              _error = null;
                            }),
                          ),
                        ),
                        const SizedBox(height: 20),
                        AnimatedSize(
                          duration: const Duration(milliseconds: 200),
                          child: _register
                              ? Padding(
                                  padding: const EdgeInsets.only(bottom: 12),
                                  child: TextFormField(
                                    controller: _name,
                                    textCapitalization:
                                        TextCapitalization.words,
                                    autofillHints: const [
                                      AutofillHints.nickname,
                                    ],
                                    decoration: InputDecoration(
                                      labelText: tr('Meno alebo prezývka'),
                                      prefixIcon: Icon(Icons.person_outline),
                                    ),
                                    validator: (v) => (v ?? '').trim().isEmpty
                                        ? tr('Zadaj meno')
                                        : null,
                                  ),
                                )
                              : const SizedBox(width: double.infinity),
                        ),
                        TextFormField(
                          controller: _email,
                          keyboardType: TextInputType.emailAddress,
                          autofillHints: const [AutofillHints.email],
                          decoration: const InputDecoration(
                            labelText: 'E-mail',
                            prefixIcon: Icon(Icons.mail_outline),
                          ),
                          validator: (v) => (v ?? '').contains('@')
                              ? null
                              : tr('Zadaj platný e-mail'),
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _password,
                          obscureText: _hidePassword,
                          autofillHints: [
                            _register
                                ? AutofillHints.newPassword
                                : AutofillHints.password,
                          ],
                          decoration: InputDecoration(
                            labelText: tr('Heslo'),
                            prefixIcon: const Icon(Icons.lock_outline),
                            suffixIcon: IconButton(
                              tooltip: _hidePassword
                                  ? tr('Zobraziť heslo')
                                  : tr('Skryť heslo'),
                              icon: Icon(
                                _hidePassword
                                    ? Icons.visibility_outlined
                                    : Icons.visibility_off_outlined,
                              ),
                              onPressed: () => setState(
                                () => _hidePassword = !_hidePassword,
                              ),
                            ),
                          ),
                          validator: (v) => (v ?? '').length < 6
                              ? tr('Heslo musí mať aspoň 6 znakov')
                              : null,
                          onFieldSubmitted: (_) => _submit(),
                        ),
                        if (_register) ...[
                          const SizedBox(height: 8),
                          CheckboxListTile(
                            contentPadding: EdgeInsets.zero,
                            controlAffinity: ListTileControlAffinity.leading,
                            value: _consent,
                            onChanged: (v) =>
                                setState(() => _consent = v ?? false),
                            title: Text(
                              tr(
                                'Mám aspoň 16 rokov a súhlasím s podmienkami '
                                'používania a zásadami ochrany súkromia.',
                              ),
                            ),
                          ),
                          Wrap(
                            spacing: 8,
                            children: [
                              TextButton(
                                onPressed: () => Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) =>
                                        const LegalScreen(privacy: false),
                                  ),
                                ),
                                child: Text(tr('Podmienky')),
                              ),
                              TextButton(
                                onPressed: () => Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) =>
                                        const LegalScreen(privacy: true),
                                  ),
                                ),
                                child: Text(tr('Zásady súkromia')),
                              ),
                            ],
                          ),
                        ],
                        if (_error != null) ...[
                          const SizedBox(height: 12),
                          _Banner(
                            text: _error!,
                            icon: Icons.error_outline,
                            color: scheme.errorContainer,
                            onColor: scheme.onErrorContainer,
                          ),
                        ],
                        if (_info != null) ...[
                          const SizedBox(height: 12),
                          _Banner(
                            text: _info!,
                            icon: Icons.mark_email_read_outlined,
                            color: scheme.secondaryContainer,
                            onColor: scheme.onSecondaryContainer,
                          ),
                        ],
                        const SizedBox(height: 24),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton(
                            onPressed: _busy ? null : _submit,
                            child: _busy
                                ? const SizedBox.square(
                                    dimension: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : Text(
                                    _register
                                        ? tr('Zaregistrovať sa')
                                        : tr('Prihlásiť'),
                                  ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({
    required this.text,
    required this.icon,
    required this.color,
    required this.onColor,
  });
  final String text;
  final IconData icon;
  final Color color;
  final Color onColor;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(14),
    ),
    child: Row(
      children: [
        Icon(icon, color: onColor),
        const SizedBox(width: 12),
        Expanded(
          child: Text(text, style: TextStyle(color: onColor)),
        ),
      ],
    ),
  );
}
