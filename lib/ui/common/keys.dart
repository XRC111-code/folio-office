import 'package:flutter/services.dart';

/// Convenience helpers for modifier state that also work in Flutter 3.0, whose
/// `RawKeyboard`/`HardwareKeyboard` APIs differ from newer releases.
class Keys {
  Keys._();

  static bool get shift =>
      RawKeyboard.instance.keysPressed.contains(LogicalKeyboardKey.shiftLeft) ||
      RawKeyboard.instance.keysPressed.contains(LogicalKeyboardKey.shiftRight);

  static bool get control =>
      RawKeyboard.instance.keysPressed.contains(LogicalKeyboardKey.controlLeft) ||
      RawKeyboard.instance.keysPressed.contains(LogicalKeyboardKey.controlRight) ||
      RawKeyboard.instance.keysPressed.contains(LogicalKeyboardKey.metaLeft) ||
      RawKeyboard.instance.keysPressed.contains(LogicalKeyboardKey.metaRight);
}
