import 'package:flutter/material.dart';
import 'browser.dart';
import 'connection.dart';
import 'file_api.dart';

void main() => runApp(const MyApp());

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    ThemeData theme(Brightness brightness) => ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(
        seedColor: const Color(0xff136c65),
        brightness: brightness,
      ),
      inputDecorationTheme: const InputDecorationTheme(
        border: OutlineInputBorder(),
      ),
    );
    return MaterialApp(
      title: '文件浏览器',
      debugShowCheckedModeBanner: false,
      theme: theme(Brightness.light),
      darkTheme: theme(Brightness.dark),
      home: const ConnectionPage(),
    );
  }
}

class ConnectionPage extends StatefulWidget {
  const ConnectionPage({super.key});
  @override
  State<ConnectionPage> createState() => _ConnectionPageState();
}

class _ConnectionPageState extends State<ConnectionPage> {
  final address = TextEditingController();
  List<Connection> found = [];
  FileApi? api;
  String? error;
  bool busy = true;

  @override
  void initState() {
    super.initState();
    _restore();
  }

  @override
  void dispose() {
    api?.close();
    address.dispose();
    super.dispose();
  }

  Future<void> _restore() async {
    final saved = await Connection.read();
    if (!mounted) return;
    if (saved == null) {
      await _discover();
    } else {
      address.text = saved.base.toString();
      await _connect(saved, fallback: saved.automatic);
    }
  }

  Future<void> _discover([String? previous]) async {
    setState(() {
      busy = true;
      error = null;
      found = [];
    });
    try {
      final results = await Connection.discover();
      if (!mounted) return;
      if (previous != null) {
        for (final result in results) {
          if (result.id == previous) {
            await _connect(result);
            return;
          }
        }
      }
      setState(() {
        found = results;
        busy = false;
        if (results.isEmpty) error = '未发现电脑。请确认在同一局域网，或手动输入地址。';
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          busy = false;
          error = '自动发现不可用，请手动输入地址';
        });
      }
    }
  }

  Future<void> _connect(Connection target, {bool fallback = false}) async {
    setState(() {
      busy = true;
      error = null;
    });
    final next = FileApi(target.base);
    try {
      final id = await next.info();
      if (target.automatic && target.id != id) {
        throw const FormatException('电脑标识已变化');
      }
      if (!mounted) {
        next.close();
        return;
      }
      try {
        await Connection(target.base, id, target.automatic).save();
      } catch (_) {
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('无法保存地址，本次仍可使用')));
        }
      }
      if (!mounted) {
        next.close();
        return;
      }
      setState(() {
        address.text = target.base.toString();
        busy = false;
        api = next;
        found = [];
      });
    } catch (e) {
      next.close();
      if (!mounted) return;
      if (fallback && e is! ApiError) {
        await _discover(target.id);
        return;
      }
      setState(() {
        busy = false;
        error = e is ApiError ? e.toString() : '连接失败，请检查服务器地址、网络和服务版本';
      });
    }
  }

  void _manual() {
    try {
      _connect(Connection(serverUri(address.text), null, false));
    } on FormatException {
      setState(() => error = '请输入有效的 HTTP 或 HTTPS 地址');
    }
  }

  void _switch() {
    api?.close();
    setState(() => api = null);
    _discover();
  }

  @override
  Widget build(BuildContext context) {
    if (api != null) return Browser(api: api!, changeServer: _switch);
    return Scaffold(
      appBar: AppBar(title: const Text('连接电脑')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: ListView(
              padding: const EdgeInsets.all(24),
              children: [
                Icon(
                  Icons.devices_rounded,
                  size: 64,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(height: 24),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '附近的电脑',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                    TextButton.icon(
                      onPressed: busy ? null : _discover,
                      icon: const Icon(Icons.refresh),
                      label: const Text('重新发现'),
                    ),
                  ],
                ),
                if (busy) const LinearProgressIndicator(),
                for (final item in found)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.computer),
                    title: Text(item.base.authority),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: busy ? null : () => _connect(item),
                  ),
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Text(
                      error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                const Divider(height: 48),
                TextField(
                  controller: address,
                  enabled: !busy,
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  onSubmitted: (_) => _manual(),
                  decoration: const InputDecoration(
                    labelText: '手动连接',
                    hintText: 'http://电脑地址:11451',
                  ),
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: busy ? null : _manual,
                  child: const Text('连接'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
