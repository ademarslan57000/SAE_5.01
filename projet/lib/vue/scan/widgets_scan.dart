// Petits widgets du scanner : carte des équipements requis, bandeau d'erreur,
// bouton rond et viseur.

import 'dart:ui';
import 'package:flutter/material.dart';
import '../../modele/equipement.dart';
import '../../service/scanner_qualite_service.dart';

class BanniereErreurScan extends StatelessWidget {
  final DiagnosticScan diagnostic;
  const BanniereErreurScan({super.key, required this.diagnostic});

  IconData get _icone {
    switch (diagnostic.erreur) {
      case TypeErreurScan.imageSombre:
        return Icons.brightness_low;
      case TypeErreurScan.personneAbsente:
        return Icons.person_off;
      case TypeErreurScan.plusieursPersonnes:
        return Icons.groups;
      case TypeErreurScan.aucune:
        return Icons.check_circle;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.red.shade900.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.redAccent, width: 1.2),
      ),
      child: Row(
        children: [
          Icon(_icone, color: Colors.amberAccent, size: 28),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  diagnostic.titre,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  diagnostic.message,
                  style: const TextStyle(color: Colors.white70, fontSize: 12),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class CarteStatutEpi extends StatelessWidget {
  final List<Equipement> equipements;
  final bool Function(Equipement) isDetected;
  final bool conforme;

  const CarteStatutEpi({
    super.key,
    required this.equipements,
    required this.isDetected,
    required this.conforme,
  });

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          color: Colors.black38,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'ÉQUIPEMENTS REQUIS',
                    style: TextStyle(
                      color: Colors.white70,
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text(
                    conforme ? 'CONFORME' : 'NON CONFORME',
                    style: TextStyle(
                      color: conforme ? Colors.greenAccent : Colors.orangeAccent,
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: equipements.map((eq) {
                  final active = isDetected(eq);
                  return Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: active
                          ? Colors.green.withValues(alpha: 0.25)
                          : Colors.red.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: active ? Colors.greenAccent : Colors.redAccent,
                        width: 0.8,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          active ? Icons.check : Icons.close,
                          size: 13,
                          color: active ? Colors.greenAccent : Colors.redAccent,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          '${eq.icon} ${eq.nom}',
                          style: const TextStyle(color: Colors.white, fontSize: 12),
                        ),
                      ],
                    ),
                  );
                }).toList(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class BoutonRond extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  const BoutonRond({super.key, required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(color: Colors.black38, shape: BoxShape.circle),
      child: IconButton(icon: Icon(icon, color: Colors.white, size: 20), onPressed: onTap),
    );
  }
}


class ViseurPainter extends CustomPainter {
  final Color color;
  ViseurPainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..strokeWidth = 2.5
      ..style = PaintingStyle.stroke;
    const l = 24.0;
    canvas.drawLine(Offset.zero, const Offset(l, 0), p);
    canvas.drawLine(Offset.zero, const Offset(0, l), p);
    canvas.drawLine(Offset(size.width, 0), Offset(size.width - l, 0), p);
    canvas.drawLine(Offset(size.width, 0), Offset(size.width, l), p);
    canvas.drawLine(Offset(0, size.height), Offset(l, size.height), p);
    canvas.drawLine(Offset(0, size.height), Offset(0, size.height - l), p);
    canvas.drawLine(Offset(size.width, size.height), Offset(size.width - l, size.height), p);
    canvas.drawLine(Offset(size.width, size.height), Offset(size.width, size.height - l), p);
  }

  @override
  bool shouldRepaint(covariant ViseurPainter oldDelegate) => oldDelegate.color != color;
}
