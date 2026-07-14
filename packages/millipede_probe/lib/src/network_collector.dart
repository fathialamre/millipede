import 'dart:collection';
import 'dart:io';

/// Ring buffer of HTTP calls made through dart:io HttpClient.
class NetworkCollector {
  NetworkCollector(this.capacity);

  static final NetworkCollector instance = NetworkCollector(200);

  final int capacity;
  final ListQueue<Map<String, Object?>> _records = ListQueue();

  void install() {
    HttpOverrides.global =
        MilliHttpOverrides(collector: this, previous: HttpOverrides.current);
  }

  void record({
    required String method,
    required String url,
    required int status,
    required int durationMs,
    String? error,
  }) {
    if (_records.length >= capacity) _records.removeFirst();
    _records.addLast({
      'ts': DateTime.now().toUtc().toIso8601String(),
      'method': method,
      'url': url,
      'status': status,
      'durationMs': durationMs,
      // ignore: use_null_aware_elements
      if (error != null) 'error': error,
    });
  }

  List<Map<String, Object?>> tail(int limit) {
    final list = _records.toList();
    return list.length <= limit ? list : list.sublist(list.length - limit);
  }
}

class MilliHttpOverrides extends HttpOverrides {
  MilliHttpOverrides({required this.collector, this.previous});

  final NetworkCollector collector;
  final HttpOverrides? previous;

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    final inner = previous?.createHttpClient(context) ??
        super.createHttpClient(context);
    return _RecordingHttpClient(inner, collector);
  }
}

/// Forwards everything to [_inner]; observes request completion via
/// HttpClientRequest.done so no request/response wrappers are needed.
class _RecordingHttpClient implements HttpClient {
  _RecordingHttpClient(this._inner, this._collector);

  final HttpClient _inner;
  final NetworkCollector _collector;

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async {
    final sw = Stopwatch()..start();
    final upper = method.toUpperCase();
    try {
      final req = await _inner.openUrl(method, url);
      req.done.then((res) {
        _collector.record(
          method: upper,
          url: url.toString(),
          status: res.statusCode,
          durationMs: sw.elapsedMilliseconds,
        );
      }, onError: (Object e) {
        _collector.record(
          method: upper,
          url: url.toString(),
          status: -1,
          durationMs: sw.elapsedMilliseconds,
          error: e.toString(),
        );
      });
      return req;
    } catch (e) {
      _collector.record(
        method: upper,
        url: url.toString(),
        status: -1,
        durationMs: sw.elapsedMilliseconds,
        error: e.toString(),
      );
      rethrow;
    }
  }

  @override
  Future<HttpClientRequest> open(
          String method, String host, int port, String path) =>
      openUrl(method, Uri(scheme: 'http', host: host, port: port, path: path));

  @override
  Future<HttpClientRequest> getUrl(Uri url) => openUrl('GET', url);
  @override
  Future<HttpClientRequest> get(String host, int port, String path) =>
      open('GET', host, port, path);
  @override
  Future<HttpClientRequest> postUrl(Uri url) => openUrl('POST', url);
  @override
  Future<HttpClientRequest> post(String host, int port, String path) =>
      open('POST', host, port, path);
  @override
  Future<HttpClientRequest> putUrl(Uri url) => openUrl('PUT', url);
  @override
  Future<HttpClientRequest> put(String host, int port, String path) =>
      open('PUT', host, port, path);
  @override
  Future<HttpClientRequest> deleteUrl(Uri url) => openUrl('DELETE', url);
  @override
  Future<HttpClientRequest> delete(String host, int port, String path) =>
      open('DELETE', host, port, path);
  @override
  Future<HttpClientRequest> headUrl(Uri url) => openUrl('HEAD', url);
  @override
  Future<HttpClientRequest> head(String host, int port, String path) =>
      open('HEAD', host, port, path);
  @override
  Future<HttpClientRequest> patchUrl(Uri url) => openUrl('PATCH', url);
  @override
  Future<HttpClientRequest> patch(String host, int port, String path) =>
      open('PATCH', host, port, path);

  @override
  Duration get idleTimeout => _inner.idleTimeout;
  @override
  set idleTimeout(Duration value) => _inner.idleTimeout = value;
  @override
  Duration? get connectionTimeout => _inner.connectionTimeout;
  @override
  set connectionTimeout(Duration? value) => _inner.connectionTimeout = value;
  @override
  int? get maxConnectionsPerHost => _inner.maxConnectionsPerHost;
  @override
  set maxConnectionsPerHost(int? value) =>
      _inner.maxConnectionsPerHost = value;
  @override
  bool get autoUncompress => _inner.autoUncompress;
  @override
  set autoUncompress(bool value) => _inner.autoUncompress = value;
  @override
  String? get userAgent => _inner.userAgent;
  @override
  set userAgent(String? value) => _inner.userAgent = value;
  @override
  set authenticate(
          Future<bool> Function(Uri url, String scheme, String? realm)? f) =>
      _inner.authenticate = f;
  @override
  void addCredentials(
          Uri url, String realm, HttpClientCredentials credentials) =>
      _inner.addCredentials(url, realm, credentials);
  @override
  set connectionFactory(
          Future<ConnectionTask<Socket>> Function(
                  Uri url, String? proxyHost, int? proxyPort)?
              f) =>
      _inner.connectionFactory = f;
  @override
  set findProxy(String Function(Uri url)? f) => _inner.findProxy = f;
  @override
  set authenticateProxy(
          Future<bool> Function(
                  String host, int port, String scheme, String? realm)?
              f) =>
      _inner.authenticateProxy = f;
  @override
  void addProxyCredentials(String host, int port, String realm,
          HttpClientCredentials credentials) =>
      _inner.addProxyCredentials(host, port, realm, credentials);
  @override
  set badCertificateCallback(
          bool Function(X509Certificate cert, String host, int port)?
              callback) =>
      _inner.badCertificateCallback = callback;
  @override
  set keyLog(Function(String line)? callback) => _inner.keyLog = callback;
  @override
  void close({bool force = false}) => _inner.close(force: force);
}
