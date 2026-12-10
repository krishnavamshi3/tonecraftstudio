import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'core/firebase/firebase_bootstrap.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await FirebaseBootstrap.ensureInitialized();

  // ProviderScope is the composition root (ADR-0004): every port is bound to an
  // implementation inside Riverpod providers, nowhere else.
  runApp(const ProviderScope(child: ToneCraftApp()));
}
