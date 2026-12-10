// A server for http_test.dart, on the VM: it answers CORS preflights, serves
// a style with a raster source and its tiles, and sends the test each GET
// request's path and headers.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:stream_channel/stream_channel.dart';

// A 1x1 opaque PNG.
final _tile = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR42mP4z8AAAAMBAQD3A0FDAAAAAElFTkSuQmCC',
);

Future<void> hybridMain(StreamChannel<Object?> channel) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final base = 'http://127.0.0.1:${server.port}';
  channel.sink.add(base);
  server.listen((request) async {
    final response = request.response;
    response.headers
      ..set('Access-Control-Allow-Origin', '*')
      ..set('Access-Control-Allow-Headers', 'X-Access-Key')
      ..set('Access-Control-Allow-Methods', 'GET');
    if (request.method == 'OPTIONS') {
      response.statusCode = HttpStatus.noContent;
      await response.close();
      return;
    }
    channel.sink.add({
      'path': request.uri.path,
      'key': request.headers.value('x-access-key'),
      'userAgent': request.headers.value('user-agent'),
    });
    if (request.uri.path == '/style.json') {
      response.headers.contentType = ContentType.json;
      response.write(
        jsonEncode({
          'version': 8,
          'sources': {
            'tiles': {
              'type': 'raster',
              'tiles': ['$base/tiles/{z}/{x}/{y}.png'],
              'tileSize': 256,
            },
          },
          'layers': [
            {'id': 'tiles', 'type': 'raster', 'source': 'tiles'},
          ],
        }),
      );
    } else if (request.uri.path.startsWith('/tiles/')) {
      response.headers.contentType = ContentType('image', 'png');
      response.add(Uint8List.fromList(_tile));
    } else {
      response.statusCode = HttpStatus.notFound;
    }
    await response.close();
  });
}
