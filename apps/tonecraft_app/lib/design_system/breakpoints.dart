import 'package:flutter/widgets.dart';

/// Responsive breakpoints for phone / tablet / expanded (future web, desktop).
/// Features must adapt to these, never hard-code a phone-only pixel layout.
enum FormFactor { compact, medium, expanded }

class Breakpoints {
  static const double medium = 600; // >= tablet portrait
  static const double expanded = 1024; // >= tablet landscape / desktop / web

  static FormFactor of(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    if (width >= expanded) return FormFactor.expanded;
    if (width >= medium) return FormFactor.medium;
    return FormFactor.compact;
  }
}
