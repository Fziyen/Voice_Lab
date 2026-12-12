import 'package:material_ui/material_ui.dart';

/// Keeps controls reachable in short windows and at large text sizes; they
/// scroll separately only when needed.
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
