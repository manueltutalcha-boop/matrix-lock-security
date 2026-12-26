import 'dart:async';

import 'package:flutter/material.dart';

import '../models/lock_config.dart';

/// Displays an auto-dismissing 5-second update popup offering "Actualizar" or "Más tarde".
/// Returns `true` if the user taps "Actualizar", or `false` if dismissed/timed out.
Future<bool> showUpdatePopupDialog(
  BuildContext context, {
  required UpdateInfo info,
  required Color accentColor,
  int autoCloseSeconds = 5,
}) async {
  final result = await showDialog<bool>(
    context: context,
    barrierDismissible: true,
    builder: (ctx) => _UpdateCountdownDialog(
      info: info,
      accentColor: accentColor,
      autoCloseSeconds: autoCloseSeconds,
    ),
  );
  return result == true;
}

class _UpdateCountdownDialog extends StatefulWidget {
  const _UpdateCountdownDialog({
    required this.info,
    required this.accentColor,
    required this.autoCloseSeconds,
  });

  final UpdateInfo info;
  final Color accentColor;
  final int autoCloseSeconds;

  @override
  State<_UpdateCountdownDialog> createState() => _UpdateCountdownDialogState();
}

class _UpdateCountdownDialogState extends State<_UpdateCountdownDialog> {
  static const int _tickMs = 100;
  late final int _totalMs;
  late int _remainingMs;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _totalMs = widget.autoCloseSeconds * 1000;
    _remainingMs = _totalMs;
    _timer = Timer.periodic(const Duration(milliseconds: _tickMs), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      final next = _remainingMs - _tickMs;
      if (next <= 0) {
        timer.cancel();
        Navigator.of(context).pop(false);
      } else {
        setState(() => _remainingMs = next);
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final secondsLeft = (_remainingMs / 1000).ceil().clamp(1, widget.autoCloseSeconds);
    final progress = (_remainingMs / _totalMs).clamp(0.0, 1.0);

    return AlertDialog(
      backgroundColor: const Color(0xFF0E150F),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: widget.accentColor.withValues(alpha: 0.55)),
      ),
      title: Row(
        children: [
          Icon(Icons.system_update, color: widget.accentColor),
          const SizedBox(width: 10),
          const Expanded(
            child: Text(
              'Actualización disponible',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Nueva versión v${widget.info.latestVersion} lista para instalar.',
            style: TextStyle(
              color: widget.accentColor,
              fontWeight: FontWeight.w600,
              fontSize: 14,
            ),
          ),
          if (widget.info.releaseNotes.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              widget.info.releaseNotes,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white70, fontSize: 13),
            ),
          ],
          const SizedBox(height: 14),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 4,
              backgroundColor: Colors.white12,
              color: widget.accentColor,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Se cerrará automáticamente en ${secondsLeft}s',
            style: const TextStyle(color: Colors.white54, fontSize: 11.5),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () {
            _timer?.cancel();
            Navigator.of(context).pop(false);
          },
          child: const Text('Más tarde'),
        ),
        FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: widget.accentColor,
            foregroundColor: Colors.black,
          ),
          onPressed: widget.info.downloadUrl.isNotEmpty
              ? () {
                  _timer?.cancel();
                  Navigator.of(context).pop(true);
                }
              : null,
          icon: const Icon(Icons.download, size: 18),
          label: const Text(
            'Actualizar',
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
        ),
      ],
    );
  }
}
