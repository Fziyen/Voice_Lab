import 'package:flutter/material.dart';

/// Keep content reachable in short windows and at very large text scales.
/// The dock stays on screen; its controls scroll separately only when necessary.
class AdaptiveControlDock extends StatelessWidget {
  const AdaptiveControlDock({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: BoxConstraints(
      maxHeight: MediaQuery.sizeOf(context).height * .42,
    ),
    child: SingleChildScrollView(primary: false, child: child),
  );
}
