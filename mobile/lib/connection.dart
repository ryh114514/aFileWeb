import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'file_api.dart';

class Connection {
  final Uri base;
  final String? id;
  final bool automatic;
  const Connection(this.base, this.id, this.automatic);

  static Future<File> _file() async {
    final directory = await getApplicationDocumentsDirectory();
    return File('${directory.path}/server_config.json');
  }

  static Future<Connection?> read() async {
    try {
      final data = jsonDecode(await (await _file()).readAsString());
      final uri = serverUri(data['server_url']);
      // Earlier builds stored the Spring port. Let discovery select the new entrance.
      if (data['server_id'] == null && uri.port == 8080) return null;
      return Connection(uri, data['server_id'], data['automatic'] == true);
    } catch (_) {
      return null;
    }
  }

  Future<void> save() async {
    await (await _file()).writeAsString(
      jsonEncode({
        'server_url': base.toString(),
        'server_id': id,
        'automatic': automatic,
      }),
    );
  }

  static Future<List<Connection>> discover() async {
    final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
    final found = <String, Connection>{};
    try {
      socket.broadcastEnabled = true;
      socket.listen((event) {
        if (event != RawSocketEvent.read) return;
        final packet = socket.receive();
        if (packet == null) return;
        final data = ascii.decode(packet.data, allowInvalid: true).split(' ');
        if (data.length != 3 || data.first != 'Finder/2') return;
        final port = int.tryParse(data.last);
        if (port == null || port < 1 || port > 65535) return;
        final base = Uri(
          scheme: 'http',
          host: packet.address.address,
          port: port,
          path: '/',
        );
        found[base.toString()] = Connection(base, data[1], true);
      }, onError: (Object _) {});
      for (var i = 0; i < 2; i++) {
        socket.send(
          ascii.encode('Finder/2 discover'),
          InternetAddress('255.255.255.255'),
          11453,
        );
        await Future<void>.delayed(const Duration(milliseconds: 650));
      }
      return found.values.toList();
    } finally {
      socket.close();
    }
  }
}
