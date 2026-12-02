import 'package:flutter/material.dart';

import '../../core/widgets/common.dart';
import '../../core/widgets/pulse_loader.dart';

/// Stage 2 of the two-stage splash (B8): the DIU gate photo with the logo
/// and a pulse animation while the session loads.
class GateSplash extends StatelessWidget {
  const GateSplash({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        fit: StackFit.expand,
        children: [
          Image.asset(
            'assets/brand/gate.jpg',
            fit: BoxFit.cover,
            semanticLabel: 'Daffodil International University campus',
          ),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0x33000000), Color(0x22000000), Color(0xCC062A24)],
                stops: [0.0, 0.5, 1.0],
              ),
            ),
          ),
          // A few seconds of branding: the text grows only up to 140 % so the
          // splash fits small phones at the largest font size.
          SafeArea(
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.4,
              child: Column(
                children: [
                  const Spacer(flex: 5),
                  const AppLogo(size: 116, heroTag: 'app-logo'),
                  const SizedBox(height: 18),
                  const Text(
                    'DIU Pulse',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 30,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.5,
                      shadows: [Shadow(blurRadius: 12, color: Colors.black54)],
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Smart Events and Club Activities Hub',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w500,
                      shadows: [Shadow(blurRadius: 10, color: Colors.black54)],
                    ),
                  ),
                  const SizedBox(height: 22),
                  const PulseLine(),
                  const Spacer(flex: 2),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 18),
                    child: Text(
                      'Daffodil International University',
                      style: TextStyle(color: Colors.white.withValues(alpha: 0.9), fontSize: 12.5),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
