import 'package:flutter/widgets.dart';

import 'auth_service.dart';

class AuthScope extends InheritedNotifier<AuthService> {
  const AuthScope({
    super.key,
    required AuthService authService,
    required super.child,
  }) : super(notifier: authService);

  static AuthService of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AuthScope>();
    assert(scope != null, 'No AuthScope found above this context.');
    return scope!.notifier!;
  }

  /// Reads the auth service once without subscribing; null when absent.
  static AuthService? maybeRead(BuildContext context) =>
      context.getInheritedWidgetOfExactType<AuthScope>()?.notifier;
}
