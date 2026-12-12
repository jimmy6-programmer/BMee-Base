import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

void safePop(BuildContext context) {
  if (context.canPop()) {
    context.pop();
  } else {
    context.go('/home');
  }
}
