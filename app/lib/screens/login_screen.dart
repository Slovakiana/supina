import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show AuthException;

import '../app_scope.dart';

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
            _info =
                'Poslali sme ti e-mail. Potvrď registráciu kliknutím na odkaz '
                'a potom sa prihlás.';
          });
        }
      } else {
        await repo.signIn(email: _email.text.trim(), password: _password.text);
      }
    } on AuthException catch (e) {
      if (mounted) setState(() => _error = _translate(e.message));
    } catch (e) {
      if (mounted) setState(() => _error = 'Niečo sa pokazilo: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _translate(String msg) {
    final m = msg.toLowerCase();
    if (m.contains('invalid login')) return 'Nesprávny e-mail alebo heslo.';
    if (m.contains('not confirmed')) {
      return 'E-mail ešte nie je potvrdený. Klikni na odkaz v e-maile.';
    }
    if (m.contains('already registered')) {
      return 'Tento e-mail je už zaregistrovaný. Prihlás sa.';
    }
    if (m.contains('rate limit')) {
      return 'Príliš veľa pokusov. Skús to o chvíľu znova.';
    }
    return msg;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Form(
              key: _form,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.set_meal,
                    size: 72,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(height: 12),
                  Text('Šupina', style: theme.textTheme.displaySmall),
                  const SizedBox(height: 8),
                  const Text(
                    'Odfoť úlovok a zisti, kto už túto rybu chytil.',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 24),
                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(value: false, label: Text('Prihlásenie')),
                      ButtonSegment(value: true, label: Text('Registrácia')),
                    ],
                    selected: {_register},
                    onSelectionChanged: (v) =>
                        setState(() => _register = v.first),
                  ),
                  const SizedBox(height: 16),
                  if (_register) ...[
                    TextFormField(
                      controller: _name,
                      decoration: const InputDecoration(
                        labelText: 'Meno alebo prezývka',
                        border: OutlineInputBorder(),
                      ),
                      validator: (v) =>
                          (v ?? '').trim().isEmpty ? 'Zadaj meno' : null,
                    ),
                    const SizedBox(height: 12),
                  ],
                  TextFormField(
                    controller: _email,
                    keyboardType: TextInputType.emailAddress,
                    autofillHints: const [AutofillHints.email],
                    decoration: const InputDecoration(
                      labelText: 'E-mail',
                      border: OutlineInputBorder(),
                    ),
                    validator: (v) =>
                        (v ?? '').contains('@') ? null : 'Zadaj platný e-mail',
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _password,
                    obscureText: true,
                    autofillHints: const [AutofillHints.password],
                    decoration: const InputDecoration(
                      labelText: 'Heslo',
                      border: OutlineInputBorder(),
                    ),
                    validator: (v) => (v ?? '').length < 6
                        ? 'Heslo musí mať aspoň 6 znakov'
                        : null,
                    onFieldSubmitted: (_) => _submit(),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      _error!,
                      style: TextStyle(color: theme.colorScheme.error),
                    ),
                  ],
                  if (_info != null) ...[
                    const SizedBox(height: 12),
                    Text(_info!, textAlign: TextAlign.center),
                  ],
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: _busy ? null : _submit,
                      child: _busy
                          ? const SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Text(_register ? 'Zaregistrovať sa' : 'Prihlásiť'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
