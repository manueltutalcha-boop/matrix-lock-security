import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class PinPadOverlay extends StatefulWidget {
  const PinPadOverlay({
    super.key,
    required this.expectedLength,
    required this.onPinSubmitted,
    this.accentColor = const Color(0xFF00FF41),
    this.title = 'Ingresa tu PIN',
    this.hasError = false,
  });

  final int expectedLength;
  final ValueChanged<String> onPinSubmitted;
  final Color accentColor;
  final String title;
  final bool hasError;

  @override
  State<PinPadOverlay> createState() => _PinPadOverlayState();
}

class _PinPadOverlayState extends State<PinPadOverlay> {
  String _entered = '';

  void _appendDigit(String digit) {
    if (_entered.length >= 8) return;
    HapticFeedback.lightImpact();
    setState(() => _entered += digit);
    if (_entered.length == widget.expectedLength) {
      final result = _entered;
      setState(() => _entered = '');
      widget.onPinSubmitted(result);
    }
  }

  void _backspace() {
    if (_entered.isEmpty) return;
    setState(() => _entered = _entered.substring(0, _entered.length - 1));
  }

  void _submitManual() {
    if (_entered.length < 4) return;
    final result = _entered;
    setState(() => _entered = '');
    widget.onPinSubmitted(result);
  }

  @override
  Widget build(BuildContext context) {
    final dotColor = widget.hasError ? Colors.redAccent : widget.accentColor;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          widget.hasError ? 'PIN incorrecto' : widget.title,
          style: TextStyle(
            color: widget.hasError ? Colors.redAccent : Colors.white70,
            fontSize: 15,
            letterSpacing: 1.1,
          ),
        ),
        const SizedBox(height: 16),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: List.generate(
            widget.expectedLength.clamp(4, 8),
            (index) => Container(
              margin: const EdgeInsets.symmetric(horizontal: 7),
              width: 12,
              height: 12,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: index < _entered.length ? dotColor : Colors.transparent,
                border: Border.all(
                  color: index < _entered.length ? dotColor : Colors.white38,
                  width: 1.5,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 24),
        for (final row in const [
          ['1', '2', '3'],
          ['4', '5', '6'],
          ['7', '8', '9'],
        ])
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: row
                  .map(
                    (digit) => _PinKeyButton(
                      label: digit,
                      accentColor: widget.accentColor,
                      onTap: () => _appendDigit(digit),
                    ),
                  )
                  .toList(),
            ),
          ),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _PinIconButton(
              icon: Icons.backspace_outlined,
              onTap: _backspace,
            ),
            _PinKeyButton(
              label: '0',
              accentColor: widget.accentColor,
              onTap: () => _appendDigit('0'),
            ),
            _PinIconButton(
              icon: Icons.check_rounded,
              color: widget.accentColor,
              onTap: _submitManual,
            ),
          ],
        ),
      ],
    );
  }
}

class _PinKeyButton extends StatelessWidget {
  const _PinKeyButton({
    required this.label,
    required this.accentColor,
    required this.onTap,
  });

  final String label;
  final Color accentColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Material(
        color: Colors.white.withValues(alpha: 0.06),
        shape: CircleBorder(
          side: BorderSide(color: accentColor.withValues(alpha: 0.35)),
        ),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 66,
            height: 66,
            child: Center(
              child: Text(
                label,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 24,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PinIconButton extends StatelessWidget {
  const _PinIconButton({
    required this.icon,
    required this.onTap,
    this.color = Colors.white70,
  });

  final IconData icon;
  final VoidCallback onTap;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Material(
        color: Colors.transparent,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 66,
            height: 66,
            child: Icon(icon, color: color, size: 24),
          ),
        ),
      ),
    );
  }
}
