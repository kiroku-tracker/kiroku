import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:kiroku/data/shikimori/rate_limiter.dart';
import 'package:kiroku/data/shikimori/shikimori_client.dart';

Map<String, dynamic> _anime(String id, String russian, int popularity) => {
  'id': id,
  'name': 'Name $id',
  'russian': russian,
  'kind': 'tv',
  'score': 8.6,
  'episodes': 12,
  'episodesAired': 7,
  'status': 'ongoing',
  'nextEpisodeAt': '2026-10-17T18:30:00+03:00',
  'airedOn': {'year': 2026, 'month': 7, 'day': null},
  'poster': {'mainUrl': 'https://shikimori.io/poster/$id.jpg'},
  'statusesStats': [
    {'status': 'watching', 'count': popularity},
  ],
};

void main() {
  test('поиск', () async {
    late http.Request sentRequest;
    final client = ShikimoriClient(
      rateLimiter: RateLimiter(interval: Duration.zero),
      httpClient: MockClient((request) async {
        sentRequest = request;
        return http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'data': {
                'animes': [
                  _anime('1', 'Менее популярное', 10),
                  _anime('2', 'Популярное', 500),
                ],
              },
            }),
          ),
          200,
        );
      }),
    );

    final results = await client.searchAnimes('фрирен');

    expect(sentRequest.headers['User-Agent'], 'Kiroku');
    expect(jsonDecode(sentRequest.body)['variables']['search'], 'фрирен');
    expect(results.map((anime) => anime.id), [2, 1]);
    final first = results.first;
    expect(first.title, 'Популярное');
    expect(first.episodesAired, 7);
    expect(first.releaseStatus, 'ongoing');
    expect(first.airedOn, '2026-07');
    expect(first.year, 2026);
    expect(first.nextEpisodeAt, DateTime.parse('2026-10-17T15:30:00Z'));
  });

  test('ошибка GraphQL', () async {
    final client = ShikimoriClient(
      rateLimiter: RateLimiter(interval: Duration.zero),
      httpClient: MockClient(
        (_) async => http.Response(
          jsonEncode({
            'errors': [
              {'message': 'bad query'},
            ],
          }),
          200,
        ),
      ),
    );

    expect(client.searchAnimes('x'), throwsA(isA<ShikimoriException>()));
  });

  test('интервал запросов', () async {
    final limiter = RateLimiter(interval: const Duration(milliseconds: 100));
    final starts = <DateTime>[];
    await Future.wait([
      for (var i = 0; i < 3; i++)
        limiter.run(() async => starts.add(DateTime.now())),
    ]);
    expect(
      starts[2].difference(starts[0]).inMilliseconds,
      greaterThanOrEqualTo(190),
    );
  });

  group('выбор адреса', () {
    const sites = ['https://a.test', 'https://b.test'];
    final answer = jsonEncode({
      'data': {'animes': <Object>[]},
    });

    setUp(() => ShikimoriClient.siteUrl = sites.first);

    ShikimoriClient clientFor(
      Future<http.Response> Function(http.Request request) handler,
    ) => ShikimoriClient(
      rateLimiter: RateLimiter(interval: Duration.zero),
      sites: sites,
      headStart: const Duration(milliseconds: 50),
      httpClient: MockClient(handler),
    );

    test('первый адрес отвечает: второй не спрашивается', () async {
      final hosts = <String>[];
      final client = clientFor((request) async {
        hosts.add(request.url.host);
        return http.Response(answer, 200);
      });

      await client.searchAnimes('x');
      await client.searchAnimes('y');

      expect(hosts, ['a.test', 'a.test']);
      expect(ShikimoriClient.siteUrl, 'https://a.test');
    });

    test('первый недоступен: дальше запросы идут на второй', () async {
      final hosts = <String>[];
      final client = clientFor((request) async {
        hosts.add(request.url.host);
        if (request.url.host == 'a.test') {
          throw http.ClientException('Connection reset', request.url);
        }
        return http.Response(answer, 200);
      });

      await client.searchAnimes('x');
      await client.searchAnimes('y');

      expect(hosts, ['a.test', 'b.test', 'b.test']);
      expect(ShikimoriClient.siteUrl, 'https://b.test');
      expect(
        ShikimoriClient.animePage(1).toString(),
        'https://b.test/animes/1',
      );
    });

    test('первый молчит: отвечает второй, не дожидаясь первого', () async {
      final hosts = <String>[];
      final client = clientFor((request) async {
        hosts.add(request.url.host);
        if (request.url.host == 'a.test') {
          await Future<void>.delayed(const Duration(seconds: 1));
        }
        return http.Response(answer, 200);
      });

      final watch = Stopwatch()..start();
      await client.searchAnimes('x');

      expect(watch.elapsedMilliseconds, lessThan(900));
      expect(ShikimoriClient.siteUrl, 'https://b.test');
    });

    test('выбранный адрес перестал отвечать: выбор заново', () async {
      final hosts = <String>[];
      var aDown = false;
      final client = clientFor((request) async {
        hosts.add(request.url.host);
        if (request.url.host == 'a.test' && aDown) {
          throw http.ClientException('Connection reset', request.url);
        }
        return http.Response(answer, 200);
      });

      await client.searchAnimes('x');
      aDown = true;
      await client.searchAnimes('y');

      expect(hosts, ['a.test', 'a.test', 'a.test', 'b.test']);
      expect(ShikimoriClient.siteUrl, 'https://b.test');
    });

    test('все адреса недоступны: ошибка', () async {
      final client = clientFor(
        (request) async =>
            throw http.ClientException('Connection reset', request.url),
      );

      expect(client.searchAnimes('x'), throwsA(isA<http.ClientException>()));
    });

    test('одновременные запросы ждут один выбор', () async {
      final hosts = <String>[];
      final client = clientFor((request) async {
        hosts.add(request.url.host);
        if (request.url.host == 'a.test') {
          throw http.ClientException('Connection reset', request.url);
        }
        return http.Response(answer, 200);
      });

      await Future.wait([
        client.searchAnimes('x'),
        client.searchAnimes('y'),
        client.searchAnimes('z'),
      ]);

      expect(hosts, ['a.test', 'b.test', 'b.test', 'b.test']);
    });
  });
}
