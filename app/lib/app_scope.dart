import 'package:flutter/widgets.dart';

import 'data/repository.dart';

/// Sprístupní repozitár celému stromu widgetov a prekreslí ho pri zmene.
class AppScope extends InheritedNotifier<SupinaRepository> {
  const AppScope({
    super.key,
    required SupinaRepository repo,
    required super.child,
  }) : super(notifier: repo);

  static SupinaRepository of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;
}
