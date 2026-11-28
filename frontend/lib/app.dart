import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:cacao/providers/state.dart';
import 'package:cacao/screens/landing/landing_page.dart';
import 'package:cacao/theme.dart';

class CacaoGradeApp extends ConsumerWidget {
  const CacaoGradeApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(themeProvider);

    return MaterialApp(
      title: 'CacaoGrade AI',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: mode,
      home: const LandingPage(),
    );
  }
}
