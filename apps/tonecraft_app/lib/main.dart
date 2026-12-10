import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';

void main() {
  // ProviderScope is the composition root (ADR-0004): every port is bound to an
  // implementation inside Riverpod providers, nowhere else.
  runApp(const ProviderScope(child: ToneCraftApp()));
}
