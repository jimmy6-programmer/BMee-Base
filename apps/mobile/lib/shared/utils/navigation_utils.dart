import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

/// Safely pops the current route or navigates to [fallbackRoute] if the
/// current screen is the root of its navigation shell (e.g. a bottom-nav tab).
///
/// Root cause: Products, Product Detail, Product Checkout, and Product Orders
/// are accessed both via bottom-nav tab切换 and via push from other screens.
/// When opened as a tab (root of the ShellRoute), `context.pop()` throws
/// "There is nothing to pop" because there is no previous route to remove.
void safePop(BuildContext context, {String fallbackRoute = '/home'}) {
  if (GoRouterState.of(context).uri.path == fallbackRoute) {
    return;
  }
  if (context.canPop()) {
    context.pop();
  } else {
    context.go(fallbackRoute);
  }
}
