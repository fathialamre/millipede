// Minimal example: install the millipede probe so an AI agent (via the
// millipede CLI / MCP) can perceive, drive, and verify this app at runtime.
//
// 1. Call MilliProbe.install() as the first line of main().
// 2. Add MilliProbe.routeObserver to MaterialApp.navigatorObservers.
// 3. Use MilliLog to surface state the agent should verify.
//
// The probe is a strict no-op in release builds, so it is safe to leave in.
import 'package:flutter/material.dart';
import 'package:millipede_probe/millipede_probe.dart';

void main() {
  MilliProbe.install();
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'millipede example',
      navigatorObservers: [MilliProbe.routeObserver],
      home: const HomePage(),
    );
  }
}

class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Home')),
      body: Center(
        child: ElevatedButton(
          onPressed: () {
            MilliLog.info('primary button tapped');
          },
          child: const Text('Tap me'),
        ),
      ),
    );
  }
}
