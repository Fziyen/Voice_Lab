import 'dart:async';
import 'package:flutter/material.dart';

/// Samples a numeric readout at most twice a second, without pacing its source
/// or any charts. Values are measured snapshots, never interpolated/averaged.
/// Missing measurements may retain the last detected value for 1.5 seconds.
/// Disable [retainMissing] on Stop, source loss, clipping or context changes.
class PacedReadout<T extends Object> extends StatefulWidget {
  const PacedReadout({
    super.key,
    required this.value,
    required this.builder,
    this.resetKey,
    this.retainMissing = false,
    this.expireMissing = true,
  });

  final T? value;
  final Widget Function(BuildContext context, T? value) builder;
  final Object? resetKey;
  final bool retainMissing;

  /// False while voice is detected but this individual acoustic feature is
  /// unavailable. Retain its last detected value until a speech pause begins.
  final bool expireMissing;

  @override
  State<PacedReadout<T>> createState() => _PacedReadoutState<T>();
}

class _PacedReadoutState<T extends Object> extends State<PacedReadout<T>> {
  T? displayed, latest;
  Timer? timer, missingTimer;
  bool pending = false, missing = false;

  @override
  void initState() {
    super.initState();
    displayed = latest = widget.value;
    missing = widget.value == null && widget.expireMissing;
    if (displayed != null) hold();
  }

  void hold() {
    timer = Timer(const Duration(milliseconds: 500), () {
      timer = null;
      if (!pending) return; // No continuing timer when the source is idle.
      pending = false;
      setState(() => displayed = latest);
      if (displayed != null) hold();
    });
  }

  void clear() {
    displayed = latest = null;
    pending = false;
    timer?.cancel();
    timer = null;
    missingTimer?.cancel();
    missingTimer = null;
  }

  @override
  void didUpdateWidget(covariant PacedReadout<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.resetKey != oldWidget.resetKey) {
      clear();
      displayed = latest = widget.value;
      missing = widget.value == null && widget.expireMissing;
      if (displayed != null) hold();
    } else if (widget.value == null) {
      if (!widget.retainMissing) {
        clear();
      } else if (!widget.expireMissing) {
        missingTimer?.cancel();
        missingTimer = null;
      } else if (!missing && latest != null) {
        // Repeated missing frames never restart the silence deadline.
        missingTimer = Timer(const Duration(milliseconds: 1500), () {
          setState(clear);
        });
      }
      missing = widget.expireMissing;
    } else {
      missing = false;
      missingTimer?.cancel();
      missingTimer = null;
      latest = widget.value;
      if (latest != displayed) {
        if (timer == null) {
          displayed = latest;
          hold();
        } else {
          pending = true;
        }
      }
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    missingTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final child = widget.builder(context, displayed);
    return widget.value == null && displayed != null
        ? Tooltip(
            message: 'Last detected value • waiting for a new measurement',
            child: Semantics(label: 'Last detected value', child: child),
          )
        : child;
  }
}
