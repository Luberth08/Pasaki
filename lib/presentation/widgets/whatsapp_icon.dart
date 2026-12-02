import 'package:flutter/material.dart';

/// Icono vectorial nativo de WhatsApp dibujado con Canvas y curvas Bézier,
/// sin dependencias externas ni fuentes adicionales.
class WhatsAppIcon extends StatelessWidget {
  final double size;
  final Color color;

  const WhatsAppIcon({
    super.key,
    this.size = 14,
    this.color = const Color(0xFF25D366),
  });

  static Path? _cachedPath;

  static Path _getPath() {
    if (_cachedPath != null) return _cachedPath!;

    const svg =
        'M12.04 2C6.58 2 2.13 6.45 2.13 11.91C2.13 13.66 2.59 15.36 3.45 16.86L2.05 22L7.3 20.62C8.75 21.41 10.38 21.83 12.04 21.83C17.5 21.83 21.95 17.38 21.95 11.92C21.95 9.27 20.92 6.78 19.05 4.91C17.18 3.04 14.69 2 12.04 2Z'
        'M17.47 14.39C17.18 14.24 15.74 13.53 15.47 13.43C15.2 13.33 15.01 13.28 14.81 13.58C14.62 13.87 14.07 14.52 13.9 14.71C13.73 14.91 13.56 14.93 13.27 14.79C12.98 14.64 12.05 14.34 10.94 13.35C10.08 12.58 9.5 11.63 9.33 11.34C9.16 11.05 9.31 10.89 9.46 10.75C9.59 10.62 9.75 10.41 9.89 10.24C10.04 10.07 10.09 9.95 10.19 9.75C10.28 9.56 10.24 9.39 10.16 9.24C10.09 9.1 9.51 7.66 9.27 7.08C9.03 6.51 8.79 6.59 8.61 6.58C8.44 6.57 8.24 6.57 8.05 6.57C7.86 6.57 7.54 6.64 7.28 6.93C7.01 7.22 6.26 7.92 6.26 9.36C6.26 10.8 7.31 12.19 7.45 12.38C7.6 12.58 9.51 15.53 12.43 16.79C13.13 17.09 13.67 17.27 14.1 17.41C14.8 17.63 15.43 17.6 15.94 17.52C16.5 17.44 17.67 16.81 17.91 16.14C18.16 15.46 18.16 14.88 18.08 14.76C18.01 14.64 17.76 14.54 17.47 14.39Z';

    final path = Path();
    final regex = RegExp(r'([MLCZ])|(-?\d*\.?\d+(?:e[-+]?\d+)?)', caseSensitive: false);
    final matches = regex.allMatches(svg).toList();

    String currentCommand = 'M';
    int i = 0;

    while (i < matches.length) {
      final text = matches[i].group(0)!;
      if (RegExp(r'[a-zA-Z]').hasMatch(text)) {
        currentCommand = text.toUpperCase();
        i++;
        if (currentCommand == 'Z') {
          path.close();
          continue;
        }
      }

      if (currentCommand == 'M' && i + 1 < matches.length) {
        final x = double.parse(matches[i++].group(0)!);
        final y = double.parse(matches[i++].group(0)!);
        path.moveTo(x, y);
        currentCommand = 'L';
      } else if (currentCommand == 'L' && i + 1 < matches.length) {
        final x = double.parse(matches[i++].group(0)!);
        final y = double.parse(matches[i++].group(0)!);
        path.lineTo(x, y);
      } else if (currentCommand == 'C' && i + 5 < matches.length) {
        final x1 = double.parse(matches[i++].group(0)!);
        final y1 = double.parse(matches[i++].group(0)!);
        final x2 = double.parse(matches[i++].group(0)!);
        final y2 = double.parse(matches[i++].group(0)!);
        final x = double.parse(matches[i++].group(0)!);
        final y = double.parse(matches[i++].group(0)!);
        path.cubicTo(x1, y1, x2, y2, x, y);
      } else {
        i++;
      }
    }

    path.fillType = PathFillType.evenOdd;
    _cachedPath = path;
    return path;
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _WhatsAppPainter(path: _getPath(), color: color),
      ),
    );
  }
}

class _WhatsAppPainter extends CustomPainter {
  final Path path;
  final Color color;

  _WhatsAppPainter({required this.path, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 24.0, size.height / 24.0);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;
    canvas.drawPath(path, paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _WhatsAppPainter oldDelegate) {
    return oldDelegate.color != color || oldDelegate.path != path;
  }
}
