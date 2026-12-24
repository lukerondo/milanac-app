import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../shared/gold_loader.dart';

/// "Continua con Apple" secondo le regole di Apple: mai più piccolo degli altri accessi, solo
/// bianco o nero, il logo ufficiale e la scritta alta il 43% del pulsante. Niente oro qui.
class AppleButton extends StatelessWidget {
  const AppleButton({super.key, required this.busy, required this.onPressed});
  final bool busy;
  final VoidCallback? onPressed;

  static const _height = 48.0, _fontSize = _height * .43;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final (back, front) = dark
        ? (Colors.white, Colors.black)
        : (Colors.black, Colors.white);
    return FilledButton(
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(_height),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        backgroundColor: back,
        foregroundColor: front,
        // Mentre si entra resta bianco o nero, solo più spento.
        disabledBackgroundColor: back.withValues(alpha: .6),
        disabledForegroundColor: front,
        textStyle: const TextStyle(
          fontFamily: bodyFont,
          fontSize: _fontSize,
          fontWeight: FontWeight.w600,
        ),
      ),
      child: busy
          ? GoldLoader(size: 20, color: front)
          // Testo grande o schermo stretto: si rimpicciolisce tutto insieme.
          : FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CustomPaint(
                    size: const Size(_fontSize * 25 / 31, _fontSize),
                    painter: _AppleLogo(front),
                  ),
                  const SizedBox(width: 8),
                  const Text('Continua con Apple', maxLines: 1),
                ],
              ),
            ),
    );
  }
}

/// Il logo di Apple, che non ammette disegni inventati: il tracciato è quello del pulsante pronto
/// `sign_in_with_apple` (licenza MIT). Prima di mandare l'app ad Apple si confronta con il file
/// ufficiale (Apple Design Resources).
class _AppleLogo extends CustomPainter {
  const _AppleLogo(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width, size.height);
    canvas.drawPath(
      Path()
        ..moveTo(.50779, .28732)
        ..cubicTo(.4593, .28732, .38424, .24241, .30519, .24404)
        ..cubicTo(.2009, .24512, .10525, .29328, .05145, .36957)
        ..cubicTo(-.05683, .5227, .02355, .74888, .12916, .87333)
        ..cubicTo(.18097, .93394, .24209, 1.00211, .32313, .99995)
        ..cubicTo(.40084, .99724, .43007, .95883, .52439, .95883)
        ..cubicTo(.61805, .95883, .64462, .99995, .72699, .99833)
        ..cubicTo(.81069, .99724, .86383, .93664, .91498, .8755)
        ..cubicTo(.97409, .80515, .99867, .73698, 1, .73319)
        ..cubicTo(.99801, .73265, .83726, .68233, .83526, .53082)
        ..cubicTo(.83394, .4042, .96214, .3436, .96812, .34089)
        ..cubicTo(.89505, .25378, .78279, .24404, .7436, .24187)
        ..cubicTo(.6413, .23538, .55561, .28732, .50779, .28732)
        ..close()
        ..moveTo(.68049, .15962)
        ..cubicTo(.72367, .11742, .75223, .05844, .74426, 0)
        ..cubicTo(.68249, .00216, .60809, .03355, .56359, .07575)
        ..cubicTo(.52373, .11309, .48919, .17315, .49849, .23051)
        ..cubicTo(.56691, .23484, .63732, .20183, .68049, .15962)
        ..close(),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_AppleLogo old) => old.color != color;
}
