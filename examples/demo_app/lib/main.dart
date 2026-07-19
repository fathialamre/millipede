import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:millipede_probe/millipede_probe.dart';
import 'gestures_tab.dart';

/// In-app fake API so the demo needs no internet and network capture
/// always has real dart:io traffic to record.
Future<int> startFakeApi() async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((req) async {
    final body = await utf8.decoder.bind(req).join();
    final res = req.response;
    if (req.method == 'POST' && req.uri.path == '/auth') {
      final ok =
          body.contains('user@demo.com') && body.contains('secret123');
      res.statusCode = ok ? 200 : 401;
      res.write(jsonEncode({'ok': ok}));
    } else if (req.uri.path == '/invoices') {
      res.write(jsonEncode([
        for (var i = 1; i <= 50; i++)
          {'id': i, 'title': 'Invoice #$i', 'amount': i * 10}
      ]));
    } else {
      res.statusCode = 404;
    }
    await res.close();
  });
  return server.port;
}

Future<void> main() async {
  MilliProbe.install();
  WidgetsFlutterBinding.ensureInitialized();
  final port = await startFakeApi();
  runApp(DemoApp(apiPort: port));
}

class DemoApp extends StatelessWidget {
  const DemoApp({super.key, required this.apiPort});

  final int apiPort;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Millipede Demo',
      navigatorObservers: [MilliProbe.routeObserver],
      routes: {
        '/': (_) => LoginScreen(apiPort: apiPort),
        '/home': (_) => HomeShell(apiPort: apiPort),
      },
    );
  }
}

Future<(int, String)> _post(int port, String path, Object body) async {
  final client = HttpClient();
  try {
    final req = await client.postUrl(
        Uri.parse('http://127.0.0.1:$port$path'));
    req.headers.contentType = ContentType.json;
    req.write(jsonEncode(body));
    final res = await req.close();
    return (res.statusCode, await utf8.decoder.bind(res).join());
  } finally {
    client.close();
  }
}

Future<(int, String)> _get(int port, String path) async {
  final client = HttpClient();
  try {
    final req = await client.getUrl(
        Uri.parse('http://127.0.0.1:$port$path'));
    final res = await req.close();
    return (res.statusCode, await utf8.decoder.bind(res).join());
  } finally {
    client.close();
  }
}

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, required this.apiPort});

  final int apiPort;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;

  Future<void> _login() async {
    setState(() => _busy = true);
    final (status, _) = await _post(widget.apiPort, '/auth',
        {'email': _email.text, 'password': _password.text});
    setState(() => _busy = false);
    if (!mounted) return;
    if (status == 200) {
      MilliLog.info('auth: login ok for ${_email.text}');
      Navigator.pushReplacementNamed(context, '/home');
    } else {
      MilliLog.warn('auth: rejected (${_email.text})');
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Invalid credentials')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Millipede Demo')),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            TextField(
              controller: _email,
              decoration: const InputDecoration(labelText: 'Email'),
            ),
            TextField(
              controller: _password,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Password'),
            ),
            const SizedBox(height: 24),
            ElevatedButton(
              onPressed: _busy ? null : _login,
              child: const Text('Login'),
            ),
          ],
        ),
      ),
    );
  }
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key, required this.apiPort});

  final int apiPort;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    const titles = ['Invoices', 'Settings', 'Gestures'];
    return Scaffold(
      appBar: AppBar(title: Text(titles[_tab])),
      body: _tab == 0
          ? InvoicesTab(apiPort: widget.apiPort)
          : _tab == 1
              ? const SettingsTab()
              : const GesturesTab(),
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _tab,
        onTap: (i) => setState(() => _tab = i),
        items: const [
          BottomNavigationBarItem(
              icon: Icon(Icons.receipt_long), label: 'Invoices'),
          BottomNavigationBarItem(
              icon: Icon(Icons.settings), label: 'Settings'),
          BottomNavigationBarItem(
              icon: Icon(Icons.gesture), label: 'Gestures'),
        ],
      ),
    );
  }
}

class InvoicesTab extends StatefulWidget {
  const InvoicesTab({super.key, required this.apiPort});

  final int apiPort;

  @override
  State<InvoicesTab> createState() => _InvoicesTabState();
}

class _InvoicesTabState extends State<InvoicesTab> {
  List<Map<String, Object?>>? _invoices;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final (status, body) = await _get(widget.apiPort, '/invoices');
    if (status == 200 && mounted) {
      setState(() => _invoices = (jsonDecode(body) as List)
          .cast<Map<String, Object?>>());
    }
  }

  @override
  Widget build(BuildContext context) {
    final invoices = _invoices;
    if (invoices == null) {
      return const Center(child: CircularProgressIndicator());
    }
    return ListView.builder(
      itemCount: invoices.length,
      itemBuilder: (_, i) => ListTile(
        title: Text(invoices[i]['title']! as String),
        trailing: Text('\$${invoices[i]['amount']}'),
      ),
    );
  }
}

class SettingsTab extends StatefulWidget {
  const SettingsTab({super.key});

  @override
  State<SettingsTab> createState() => _SettingsTabState();
}

class _SettingsTabState extends State<SettingsTab> {
  bool _dark = false;

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      SwitchListTile(
        title: const Text('Dark mode'),
        value: _dark,
        onChanged: (v) => setState(() => _dark = v),
      ),
      const Text('Version 1.0.0'),
      TextButton(
        onPressed: () =>
            Navigator.pushReplacementNamed(context, '/'),
        child: const Text('Logout'),
      ),
    ]);
  }
}
