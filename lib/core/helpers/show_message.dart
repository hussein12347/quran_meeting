import 'package:flutter/material.dart';
import 'package:toastification/toastification.dart';

class ShowMessage {
  static final GlobalKey<ScaffoldMessengerState> messengerKey =
      GlobalKey<ScaffoldMessengerState>();

  static ToastificationItem showToast(
    String message, {
    Color backgroundColor = Colors.red,
    ToastificationType? type,
    ToastificationStyle style = ToastificationStyle.fillColored,
    Duration autoCloseDuration = const Duration(seconds: 3),
    AlignmentGeometry alignment = Alignment.bottomCenter,
    BuildContext? context,
  }) {
    final resolvedType =
        type ??
        (backgroundColor == Colors.green
            ? ToastificationType.success
            : ToastificationType.error);

    return toastification.show(
      context: context,
      type: resolvedType,
      style: style,
      title: Text(
        message,
        style: const TextStyle(fontSize: 16.0, color: Colors.white),
      ),
      alignment: alignment,
      autoCloseDuration: autoCloseDuration,
      primaryColor: backgroundColor,
      backgroundColor: backgroundColor,
      foregroundColor: Colors.white,
    );
  }
}
