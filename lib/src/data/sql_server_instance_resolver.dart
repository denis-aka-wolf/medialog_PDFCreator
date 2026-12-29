import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Resolves SQL Server named instances for drivers that accept only host/port.
/// SQL Server Browser answers instance lookups on UDP 1434.
class SqlServerEndpoint {
  const SqlServerEndpoint({required this.host, required this.port});

  final String host;
  final int port;
}

class SqlServerInstanceResolver {
  const SqlServerInstanceResolver._();

  static Future<SqlServerEndpoint> resolve(String server) async {
    var value = server.trim();
    if (value.toLowerCase().startsWith('tcp:')) {
      value = value.substring(4);
    }
    if (value.isEmpty) {
      throw const FormatException('SQL Server address is empty.');
    }

    final comma = value.lastIndexOf(',');
    if (comma >= 0) {
      final explicitPort = int.tryParse(value.substring(comma + 1).trim());
      if (explicitPort == null || explicitPort < 1 || explicitPort > 65535) {
        throw FormatException('Invalid SQL Server TCP port in "$server".');
      }
      final hostAndInstance = value.substring(0, comma).trim();
      final slash = hostAndInstance.lastIndexOf(String.fromCharCode(92));
      final host = slash < 0 ? hostAndInstance : hostAndInstance.substring(0, slash);
      if (host.isEmpty) throw FormatException('Invalid SQL Server host in "$server".');
      return SqlServerEndpoint(host: host, port: explicitPort);
    }

    final slash = value.lastIndexOf(String.fromCharCode(92));
    if (slash < 0) {
      return SqlServerEndpoint(host: value, port: 1433);
    }

    final host = value.substring(0, slash).trim();
    final instance = value.substring(slash + 1).trim();
    if (host.isEmpty || instance.isEmpty) {
      throw FormatException('Invalid SQL Server instance name in "$server".');
    }

    final port = await _lookupInstancePort(host, instance);
    return SqlServerEndpoint(host: host, port: port);
  }

  static Future<int> _lookupInstancePort(String host, String instance) async {
    final addresses = await InternetAddress.lookup(
      host,
      type: InternetAddressType.IPv4,
    );
    if (addresses.isEmpty) {
      throw SocketException('No IPv4 address found for SQL Server host "$host".');
    }

    final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
    final response = Completer<int>();
    final request = <int>[0x04, ...ascii.encode(instance)];
    final subscription = socket.listen((event) {
      if (event != RawSocketEvent.read) return;
      Datagram? datagram;
      while ((datagram = socket.receive()) != null) {
        final port = parseBrowserResponse(datagram!.data, instanceName: instance);
        if (port != null && !response.isCompleted) {
          response.complete(port);
        }
      }
    });

    try {
      for (final address in addresses) {
        socket.send(request, address, 1434);
      }
      return await response.future.timeout(const Duration(seconds: 3));
    } on TimeoutException {
      throw SocketException(
        'Не удалось определить TCP-порт SQL Server instance "$instance" на "$host". '
        'SQL Server Browser должен отвечать на UDP 1434. '
        'Если Browser отключён, укажи сервер в формате host,port.',
      );
    } finally {
      await subscription.cancel();
      socket.close();
    }
  }

  /// Parses the SQL Server Browser response (0x05, length, key/value payload).
  /// Exposed so the wire format can be covered by deterministic unit tests.
  static int? parseBrowserResponse(
    List<int> packet, {
    required String instanceName,
  }) {
    if (packet.length < 3 || packet[0] != 0x05) return null;
    final declaredLength = packet[1] | (packet[2] << 8);
    if (declaredLength <= 0 || declaredLength > packet.length - 3) {
      return null;
    }
    final payload = ascii.decode(
      packet.sublist(3, 3 + declaredLength),
      allowInvalid: true,
    );
    final fields = payload.split(';');
    final values = <String, String>{};
    for (var i = 0; i + 1 < fields.length; i += 2) {
      values[fields[i].trim().toLowerCase()] = fields[i + 1].trim();
    }
    final returnedInstance = values['instancename'];
    if (returnedInstance == null ||
        returnedInstance.toLowerCase() != instanceName.toLowerCase()) {
      return null;
    }
    final tcpPort = int.tryParse(values['tcp'] ?? '');
    if (tcpPort == null || tcpPort < 1 || tcpPort > 65535) return null;
    return tcpPort;
  }
}
