import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'anime_info.dart';
import 'anime_query.dart';
import 'rate_limiter.dart';
import 'user_rate.dart';

class FranchiseParts {
  const FranchiseParts({required this.key, required this.parts});

  final String key;
  final List<AnimeInfo> parts;
}

class ShikimoriException implements Exception {
  const ShikimoriException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Запросы к Shikimori.
class ShikimoriClient {
  ShikimoriClient({
    http.Client? httpClient,
    RateLimiter? rateLimiter,
    this._sites = mirrors,
    this._headStart = const Duration(seconds: 3),
  }) : _http = httpClient ?? http.Client(),
       _limiter = rateLimiter ?? RateLimiter();

  /// Адреса сайта по порядку предпочтения. Shikimori блокируют в разных
  /// странах по-разному, поэтому рабочий адрес выбирается на ходу.
  static const mirrors = ['https://shikimori.io', 'https://shiki-mori.com'];

  /// Адрес, который ответил последним.
  static String siteUrl = mirrors.first;

  static const _userAgent = 'Kiroku';
  static const _timeout = Duration(seconds: 15);

  static const _animeFields = '''
    id name russian kind score episodes episodesAired status nextEpisodeAt
    franchise
    airedOn { year month day }
    poster { mainUrl main2xUrl originalUrl }
    statusesStats { status count }
  ''';

  static const _relationFields = 'related { relationKind anime { id } }';

  static const _detailFields = '''
    description duration rating
    genres { russian }
    studios { name }
  ''';

  final http.Client _http;
  final RateLimiter _limiter;
  final List<String> _sites;

  /// Сколько ждать первый адрес, прежде чем спрашивать следующие.
  final Duration _headStart;

  /// Рабочий адрес уже найден.
  bool _chosen = false;

  /// Идёт выбор адреса: остальные запросы ждут его.
  Future<void>? _choosing;

  /// Страница тайтла на Shikimori.
  static Uri animePage(int id) => Uri.parse('$siteUrl/animes/$id');

  /// Страница франшизы на Shikimori.
  static Uri franchisePage(int id) =>
      Uri.parse('$siteUrl/animes/$id/franchise');

  /// Поиск по названию.
  Future<List<AnimeInfo>> searchAnimes(String query, {int limit = 30}) async {
    final data = await _graphql(
      'query (\$search: String!, \$limit: Int!) '
      '{ animes(search: \$search, limit: \$limit) { $_animeFields } }',
      {'search': query, 'limit': limit},
    );
    final animes = _parseAnimes(data);
    return animes..sort((left, right) => right.popularity - left.popularity);
  }

  /// Каталог с фильтрами.
  Future<List<AnimeInfo>> browseAnimes(
    AnimeQuery query, {
    int page = 1,
    int limit = 40,
  }) async {
    final search = query.search.trim();
    final args = [
      'limit: $limit',
      'page: $page',
      'order: ${query.order.code}',
      if (search.isNotEmpty) r'search: $search',
      if (query.season case final season?) 'season: ${jsonEncode(season)}',
      if (query.kind.code case final kind?) 'kind: ${jsonEncode(kind)}',
      if (query.status.code case final status?) 'status: ${jsonEncode(status)}',
      if (query.genre case final genre?) 'genre: "${genre.id}"',
    ];
    final data = await _graphql(
      '${search.isEmpty ? 'query' : r'query ($search: String!)'} '
      '{ animes(${args.join(', ')}) { $_animeFields } }',
      {if (search.isNotEmpty) 'search': search},
    );
    return _parseAnimes(data);
  }

  Future<List<AnimeGenre>> animeGenres() async {
    final data = await _graphql(
      'query { genres(entryType: Anime) { id russian } }',
      const {},
    );
    return [
      for (final genre in (data['genres'] as List?) ?? const [])
        if (int.tryParse('${(genre as Map)['id']}') case final id?)
          AnimeGenre(id: id, name: '${genre['russian']}'),
    ]..sort((left, right) => left.name.compareTo(right.name));
  }

  /// Данные нескольких тайтлов.
  Future<List<AnimeInfo>> getAnimes(
    List<int> ids, {
    bool withRelations = false,
    bool withDetails = false,

    /// Сколько тайтлов уже загружено из всех.
    void Function(int done, int total)? onProgress,
  }) async {
    final fields = [
      _animeFields,
      if (withRelations) _relationFields,
      if (withDetails) _detailFields,
    ].join(' ');
    final result = <AnimeInfo>[];
    for (var start = 0; start < ids.length; start += 50) {
      onProgress?.call(start, ids.length);
      final chunk = ids.skip(start).take(50).toList();
      final data = await _graphql(
        'query (\$ids: String!, \$limit: Int!) '
        '{ animes(ids: \$ids, limit: \$limit) { $fields } }',
        {'ids': chunk.join(','), 'limit': chunk.length},
      );
      result.addAll(_parseAnimes(data));
    }
    return result;
  }

  /// Все части франшизы тайтла.
  Future<FranchiseParts?> getFranchise(int id) async {
    final data = await _graphql(
      'query (\$ids: String!) '
      '{ animes(ids: \$ids, limit: 1) { id franchise chronology { id } } }',
      {'ids': '$id'},
    );
    final animes = (data['animes'] as List?) ?? const [];
    if (animes.isEmpty) return null;
    final json = animes.first as Map<String, dynamic>;
    final key = json['franchise'] as String?;
    if (key == null || key.isEmpty) return null;
    final ids = {
      id,
      for (final part in (json['chronology'] as List?) ?? const [])
        int.parse((part as Map)['id'].toString()),
    };
    final parts = await getAnimes(ids.toList(), withRelations: true);
    return FranchiseParts(key: key, parts: parts);
  }

  /// Тайтл с подробностями.
  Future<AnimeInfo?> getAnime(int id) async {
    final data = await _graphql(
      'query (\$ids: String!) '
      '{ animes(ids: \$ids, limit: 1) { $_animeFields $_detailFields } }',
      {'ids': '$id'},
    );
    final animes = _parseAnimes(data);
    return animes.isEmpty ? null : animes.first;
  }

  /// Похожие тайтлы по мнению Shikimori, номерами.
  Future<List<int>> similarIds(int id) async {
    final response = await _send(
      (site) => _http.get(
        Uri.parse('$site/api/animes/$id/similar'),
        headers: {'User-Agent': _userAgent},
      ),
    );
    if (response.statusCode != 200) {
      throw ShikimoriException(
        'Shikimori ответил ошибкой ${response.statusCode}',
      );
    }
    final json = jsonDecode(utf8.decode(response.bodyBytes));
    if (json is! List) return const [];
    return [
      for (final item in json)
        if (item is Map && item['id'] != null) int.parse('${item['id']}'),
    ];
  }

  /// Пользователь по нику или ссылке.
  Future<ShikimoriUser?> findUser(String input) async {
    final nickname = nicknameOf(input);
    if (nickname.isEmpty) return null;
    final response = await _send(
      (site) => _http.get(
        Uri.parse('$site/api/users/${Uri.encodeComponent(nickname)}')
            .replace(queryParameters: {'is_nickname': '1'}),
        headers: {'User-Agent': _userAgent},
      ),
    );
    if (response.statusCode == 404) return null;
    if (response.statusCode != 200) {
      throw ShikimoriException(
        'Shikimori ответил ошибкой ${response.statusCode}',
      );
    }
    final json = jsonDecode(utf8.decode(response.bodyBytes));
    if (json is! Map || json['id'] == null) return null;
    return ShikimoriUser(
      id: int.parse(json['id'].toString()),
      nickname: (json['nickname'] as String?) ?? nickname,
      avatar: json['avatar'] as String?,
    );
  }

  /// Ник из строки или ссылки.
  static String nicknameOf(String input) {
    final text = input.trim();
    final uri = Uri.tryParse(
      text.contains('://') || !text.contains('/') ? text : 'https://$text',
    );
    if (uri != null && uri.host.contains('shiki')) {
      return uri.pathSegments.isEmpty ? '' : uri.pathSegments.first;
    }
    return text;
  }

  /// Список аниме пользователя.
  Future<List<UserRate>> userRates(
    int userId, {
    void Function(int loaded)? onProgress,
  }) async {
    const limit = 50;
    final result = <UserRate>[];
    for (var page = 1; ; page++) {
      final data = await _graphql(
        'query (\$userId: ID!, \$page: PositiveInt!, \$limit: PositiveInt!) '
        '{ userRates(userId: \$userId, targetType: Anime, page: \$page, '
        'limit: \$limit, order: { field: id, order: asc }) '
        '{ status score episodes rewatches text createdAt updatedAt '
        'anime { $_animeFields } } }',
        {'userId': '$userId', 'page': page, 'limit': limit},
      );
      final rows = (data['userRates'] as List?) ?? const [];
      for (final row in rows) {
        final json = row as Map<String, dynamic>;
        if (json['anime'] is Map) result.add(UserRate.fromGraphql(json));
      }
      onProgress?.call(result.length);
      if (rows.length < limit) return result;
    }
  }

  List<AnimeInfo> _parseAnimes(Map<String, dynamic> data) => [
    for (final json in (data['animes'] as List?) ?? const [])
      AnimeInfo.fromGraphql(json as Map<String, dynamic>),
  ];

  Future<Map<String, dynamic>> _graphql(
    String query,
    Map<String, dynamic> variables, {
    bool retried = false,
  }) async {
    final response = await _send(
      (site) => _http.post(
        Uri.parse('$site/api/graphql'),
        headers: {'Content-Type': 'application/json', 'User-Agent': _userAgent},
        body: jsonEncode({'query': query, 'variables': variables}),
      ),
    );

    if (response.statusCode == 429 && !retried) {
      final seconds = int.tryParse(response.headers['retry-after'] ?? '') ?? 1;
      await Future<void>.delayed(Duration(seconds: seconds.clamp(1, 5)));
      return _graphql(query, variables, retried: true);
    }
    if (response.statusCode != 200) {
      throw ShikimoriException(
        'Shikimori ответил ошибкой ${response.statusCode}',
      );
    }

    final payload =
        jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    final errors = payload['errors'] as List?;
    if (errors != null && errors.isNotEmpty) {
      throw ShikimoriException(
        errors.map((error) => (error as Map)['message']).join('; '),
      );
    }
    return (payload['data'] as Map<String, dynamic>?) ?? const {};
  }

  /// Запрос к рабочему адресу. Если его ещё нет или он перестал
  /// отвечать, адрес выбирается заново.
  Future<http.Response> _send(
    Future<http.Response> Function(String site) request,
  ) async {
    while (_choosing != null) {
      await _choosing;
    }
    if (_chosen) {
      final site = siteUrl;
      try {
        return await _limiter.run(() => request(site).timeout(_timeout));
      } on Exception catch (error) {
        if (!_unreachable(error)) rethrow;
        // Пока шёл запрос, адрес мог смениться: тогда он уже рабочий.
        if (siteUrl == site && _choosing == null) _chosen = false;
      }
      while (_choosing != null) {
        await _choosing;
      }
      if (_chosen) {
        return _limiter.run(() => request(siteUrl).timeout(_timeout));
      }
    }
    final done = Completer<void>();
    _choosing = done.future;
    try {
      return await _limiter.run(() => _firstAnswer(request));
    } finally {
      if (_choosing == done.future) _choosing = null;
      done.complete();
    }
  }

  /// Ответ первого адреса, который отозвался. Первому адресу даётся фора
  /// [_headStart]: следующие спрашиваются, только если он молчит или
  /// недоступен.
  Future<http.Response> _firstAnswer(
    Future<http.Response> Function(String site) request,
  ) {
    final result = Completer<http.Response>();
    var started = 0;
    var finished = 0;
    http.Response? lastResponse;
    Object? lastError;
    StackTrace? lastStack;
    late final void Function(String site) start;

    void finishIfLast() {
      if (result.isCompleted || ++finished < _sites.length) return;
      if (lastResponse case final response?) {
        result.complete(response);
      } else {
        result.completeError(lastError!, lastStack);
      }
    }

    void startRest() {
      while (started < _sites.length) {
        start(_sites[started++]);
      }
    }

    start = (site) {
      request(site)
          .timeout(_timeout)
          .then(
            (response) {
              if (result.isCompleted) return;
              if (_answered(response)) {
                siteUrl = site;
                _chosen = true;
                result.complete(response);
                return;
              }
              lastResponse = response;
              startRest();
              finishIfLast();
            },
            onError: (Object error, StackTrace stack) {
              if (result.isCompleted) return;
              lastError = error;
              lastStack = stack;
              startRest();
              finishIfLast();
            },
          );
    };

    start(_sites[started++]);
    final rest = Timer(_headStart, startRest);
    return result.future.whenComplete(rest.cancel);
  }

  /// Сайт ответил сам, а не сбой сети или его защиты.
  static bool _answered(http.Response response) =>
      response.statusCode < 300 ||
      response.statusCode == 404 ||
      response.statusCode == 429;

  /// Адрес недоступен: соединение оборвалось или ответ не пришёл вовремя.
  static bool _unreachable(Object error) =>
      error is TimeoutException ||
      error is SocketException ||
      error is TlsException ||
      error is http.ClientException;
}
