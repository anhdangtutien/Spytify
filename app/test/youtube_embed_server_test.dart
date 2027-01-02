import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:spytify_ferrum/services/youtube_embed_server.dart';

void main() {
  test('YoutubeEmbedServer requires session key, random token, and same-origin', () async {
    final tmp = await File(
      '${Directory.systemTemp.path}${Platform.pathSeparator}spytify_embed_sec_test.mp4',
    ).writeAsBytes([0, 0, 0, 1]);
    addTearDown(() async {
      if (await tmp.exists()) await tmp.delete();
    });

    final url = Uri.parse(
      await YoutubeEmbedServer.instance.localVideoEmbedUrl(filePath: tmp.path),
    );
    final key = url.queryParameters['key'] ?? '';
    final token = url.queryParameters['f'] ?? '';
    expect(key.length, 32);
    expect(token.length, 32);
    expect(token.startsWith('f'), isFalse);

    final client = HttpClient();
    addTearDown(client.close);

    // 1. Missing key -> 403 on /local-embed
    final noKeyReq = await client.getUrl(
      url.replace(queryParameters: {'f': token}),
    );
    final noKeyRes = await noKeyReq.close();
    expect(noKeyRes.statusCode, HttpStatus.forbidden);

    // 2. Valid key -> 200 on /local-embed
    final okReq = await client.getUrl(url);
    final okRes = await okReq.close();
    expect(okRes.statusCode, HttpStatus.ok);

    // 3. Cross-origin Origin header -> 403 on /local-video
    final badOriginReq = await client.getUrl(
      url.replace(path: '/local-video', queryParameters: {'f': token, 'key': key}),
    );
    badOriginReq.headers.set('origin', 'https://evil.example');
    final badOriginRes = await badOriginReq.close();
    expect(badOriginRes.statusCode, HttpStatus.forbidden);

    // 4. Valid key + same origin -> 200 on /local-video
    final goodVideoReq = await client.getUrl(
      url.replace(path: '/local-video', queryParameters: {'f': token, 'key': key}),
    );
    goodVideoReq.headers.set('origin', 'http://localhost:${url.port}');
    final goodVideoRes = await goodVideoReq.close();
    expect(goodVideoRes.statusCode, HttpStatus.ok);
  });
}
