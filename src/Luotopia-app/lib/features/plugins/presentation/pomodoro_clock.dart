import 'dart:async';

import 'package:flutter/material.dart';

/// The plugin owns the session. This face only paints the remaining wall time.
class PomodoroClock extends StatefulWidget {
  const PomodoroClock({super.key, required this.initial, this.deadline});
  final String initial;
  final int? deadline;
  @override
  State<PomodoroClock> createState() => _PomodoroClockState();
}

class _PomodoroClockState extends State<PomodoroClock>
    with WidgetsBindingObserver {
  Timer? timer;
  late int seconds;
  int remaining() => widget.deadline == null
      ? 0
      : ((widget.deadline! - DateTime.now().millisecondsSinceEpoch) / 1000)
            .ceil()
            .clamp(0, 86400);
  void restart() {
    timer?.cancel();
    seconds = remaining();
    if (seconds > 0) {
      timer = Timer.periodic(const Duration(milliseconds: 250), (_) => tick());
    }
  }

  void tick() {
    final next = remaining();
    if (next != seconds && mounted) setState(() => seconds = next);
    if (next == 0) timer?.cancel();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    restart();
  }

  @override
  void didUpdateWidget(PomodoroClock old) {
    super.didUpdateWidget(old);
    if (old.deadline != widget.deadline) restart();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) tick();
  }

  @override
  void dispose() {
    timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final value = widget.deadline == null
        ? widget.initial
        : '${(seconds ~/ 60).toString().padLeft(2, "0")}:${(seconds % 60).toString().padLeft(2, "0")}';
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
      decoration: BoxDecoration(
        color: colors.primaryContainer,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        children: [
          Icon(Icons.timer_outlined, color: colors.onPrimaryContainer),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: TextStyle(
                fontSize: 64,
                fontWeight: FontWeight.w700,
                fontFeatures: const [FontFeature.tabularFigures()],
                color: colors.onPrimaryContainer,
              ),
            ),
          ),
          if (widget.deadline != null && seconds == 0)
            Semantics(liveRegion: true, child: Text('本轮已结束，点「查看最新进度」继续')),
        ],
      ),
    );
  }
}
