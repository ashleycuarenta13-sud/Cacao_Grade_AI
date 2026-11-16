import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:cacao/widgets/modal_frame.dart';
import 'package:cacao/widgets/widgets.dart';

const _soft = Color(0xFFE6D8CF);
const _gold = Color(0xFFE6AD67);

class DevelopersDialog extends StatelessWidget {
  const DevelopersDialog({super.key});

  @override
  Widget build(BuildContext context) {
    const devs = [
      {'name': 'Rico D. Respecia', 'image': 'assets/images/rico.jpg'},
      {'name': 'Ashley C. Cuarenta', 'image': 'assets/images/ashley.jpg'},
      {
        'name': 'Princess Ivony P. Castillo',
        'image': 'assets/images/princess.jpg',
      },
    ];

    return ModalFrame(
      maxWidth: 720,
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'THE TEAM BEHIND CACAOGRADE AI',
              style: GoogleFonts.dmSans(
                fontSize: 11,
                letterSpacing: 3,
                color: _gold,
                fontWeight: FontWeight.w700,
              ),
            ),

            const SizedBox(height: 6),

            Text(
              'Meet the Developers',
              style: GoogleFonts.playfairDisplay(
                fontSize: 30,
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            ),

            const SizedBox(height: 4),

            const Text(
              'Three developers working together to bring smarter cacao assessment to mobile and web.',
              textAlign: TextAlign.center,
              style: TextStyle(color: _soft, height: 1.5),
            ),

            const SizedBox(height: 22),

            ResponsiveGrid(
              minWidth: 190,
              children: [
                for (final d in devs)
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: const Color(0x12FFFFFF),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: const Color(0x26FFFFFF)),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Developer Profile Picture
                        Container(
                          width: 94,
                          height: 94,
                          padding: const EdgeInsets.all(3),
                          decoration: const BoxDecoration(
                            shape: BoxShape.circle,
                            color: _gold,
                          ),
                          child: ClipOval(
                            child: Image.asset(
                              d['image']!,
                              width: 88,
                              height: 88,
                              fit: BoxFit.cover,
                              errorBuilder: (context, error, stackTrace) {
                                return const ColoredBox(
                                  color: Color(0xFF4A281C),
                                  child: Icon(
                                    Icons.person,
                                    size: 42,
                                    color: _gold,
                                  ),
                                );
                              },
                            ),
                          ),
                        ),

                        const SizedBox(height: 12),

                        Text(
                          d['name']!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),

                        const SizedBox(height: 3),

                        const Text(
                          'Developer',
                          style: TextStyle(
                            color: Color(0xFFB9A79C),
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),

            const SizedBox(height: 20),

            Text(
              'Code + Cacao = Impact',
              style: GoogleFonts.playfairDisplay(
                fontStyle: FontStyle.italic,
                color: _gold,
                fontSize: 17,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
