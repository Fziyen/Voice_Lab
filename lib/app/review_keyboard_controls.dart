import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Modified shortcuts deliberately avoid global Space/arrow interception.
/// EditableText focus keeps all keys for the editor.
class ReviewKeyboardControls extends StatelessWidget {
  const ReviewKeyboardControls({
    super.key,
    required this.child,
    required this.toggle,
    required this.backward,
    required this.forward,
  });
  final Widget child;
  final VoidCallback toggle, backward, forward;
  @override
  Widget build(BuildContext context) => Focus(
    canRequestFocus: false,
    onKeyEvent: (_, event) {
      if (event is! KeyDownEvent ||
          !HardwareKeyboard.instance.isAltPressed ||
          HardwareKeyboard.instance.isControlPressed ||
          HardwareKeyboard.instance.isMetaPressed) {
        return KeyEventResult.ignored;
      }
      final focused = FocusManager.instance.primaryFocus?.context;
      if (focused != null &&
          (focused.widget is EditableText ||
              focused.findAncestorWidgetOfExactType<EditableText>() != null)) {
        return KeyEventResult.ignored;
      }
      if (event.logicalKey == LogicalKeyboardKey.keyP) {
        toggle();
        return KeyEventResult.handled;
      }
      if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
        backward();
        return KeyEventResult.handled;
      }
      if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
        forward();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    },
    child: child,
  );
}
