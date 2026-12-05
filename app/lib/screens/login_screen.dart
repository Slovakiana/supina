import 'package:flutter/material.dart';

import '../app_scope.dart';

/// Dočasné prihlásenie len menom. Neskôr ho nahradí skutočné overenie
/// (e-mail / Google / Apple).
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    AppScope.of(context).signIn(name);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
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
                const SizedBox(height: 32),
                TextField(
                  controller: _name,
                  decoration: const InputDecoration(
                    labelText: 'Tvoje meno alebo prezývka',
                    border: OutlineInputBorder(),
                  ),
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _submit(),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: _submit,
                    child: const Text('Vstúpiť'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
