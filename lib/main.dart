import 'package:flutter/material.dart';

import 'ui/dashboard_screen.dart';

void main() {
  runApp(const XTrailT31DashboardApp());
}

class XTrailT31DashboardApp extends StatelessWidget {
  const XTrailT31DashboardApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'X-Trail T31 CAN Monitor by denmov',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: const Color(0xFF12151C),
        cardColor: const Color(0xFF1E232E),
      ),
      home: const DashboardScreen(),
    );
  }
}
