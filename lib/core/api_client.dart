import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';

import 'secure_store.dart';

class ApiException implements Exception {
  ApiException({
    this.statusCode,
    this.code = 'UNKNOWN',
    this.message = '请求失败，请稍后重试',
    this.details,
  });

  final int? statusCode;
  final String code;
  final String message;
  final Object? details;

  bool get isUnauthenticated => code == 'UNAUTHENTICATED' || code == 'TOKEN_EXPIRED';
  bool get isNetwork => statusCode == null;

  @override
  String toString() => message;
}

class SseEvent {
  const SseEvent(this.event, this.data);
  final String event;
  final Map<String, dynamic> data;
}

String normalizeServerUrl(String input) {
  var url = input.trim();
  if (url.isEmpty) return url;
  if (!url.startsWith('http://') && !url.startsWith('https://')) {
    url = 'https://$url';
  }
  while (url.endsWith('/')) {
    url = url.substring(0, url.length - 1);
  }
  if (url.endsWith('/api/v1')) {
    url = url.substring(0, url.length - '/api/v1'.length);
  }
  return url;
}

class ApiClient {
  ApiClient(this.store, {required this.onAuthLost}) {
    _dio = Dio(BaseOptions(
      connectTimeout: const Duration(seconds: 15),
      sendTimeout: const Duration(seconds: 20),
      receiveTimeout: const Duration(seconds: 60),
      headers: {'Content-Type': 'application/json; charset=utf-8'},
    ));
    _dio.interceptors.add(QueuedInterceptorsWrapper(
      onRequest: (options, handler) async {
        final token = await store.accessToken;
        if (token != null && token.isNotEmpty) {
          options.headers['Authorization'] = 'Bearer $token';
        }
        handler.next(options);
      },
      onError: (error, handler) async {
        final status = error.response?.statusCode;
        final path = error.requestOptions.path;
        final isAuthPath = path.startsWith('/auth/');
        if (status == 401 && !isAuthPath && error.requestOptions.extra['retried'] != true) {
          final ok = await _refreshAccessToken();
          if (ok) {
            try {
              final opts = error.requestOptions;
              opts.extra['retried'] = true;
              final token = await store.accessToken;
              opts.headers['Authorization'] = 'Bearer $token';
              final response = await _dio.fetch<dynamic>(opts);
              return handler.resolve(response);
            } catch (e) {
              return handler.next(error);
            }
          }
        }
        handler.next(error);
      },
    ));
  }

  final SecureStore store;
  final void Function() onAuthLost;
  late final Dio _dio;
  final Dio _rawDio = Dio(BaseOptions(
    connectTimeout: const Duration(seconds: 15),
    receiveTimeout: const Duration(seconds: 90),
    headers: {'Content-Type': 'application/json; charset=utf-8'},
  ));

  Future<bool>? _refreshing;

  Future<void> configureBaseUrl() async {
    final server = await store.serverUrl;
    if (server != null && server.isNotEmpty) {
      _dio.options.baseUrl = '${normalizeServerUrl(server)}/api/v1';
    }
  }

  Future<bool> _refreshAccessToken() {
    final pending = _refreshing;
    if (pending != null) return pending;
    final future = _doRefresh();
    _refreshing = future;
    future.whenComplete(() => _refreshing = null);
    return future;
  }

  Future<bool> _doRefresh() async {
    final server = await store.serverUrl;
    final refresh = await store.refreshToken;
    if (server == null || refresh == null || refresh.isEmpty) {
      return false;
    }
    try {
      final resp = await _rawDio.post<dynamic>(
        '${normalizeServerUrl(server)}/api/v1/auth/refresh',
        data: {'refreshToken': refresh},
      );
      final data = _asMap(resp.data);
      final access = data['accessToken'] as String?;
      final newRefresh = data['refreshToken'] as String?;
      if (access == null || newRefresh == null) return false;
      await store.saveTokens(accessToken: access, refreshToken: newRefresh);
      return true;
    } catch (_) {
      await store.clearTokens();
      onAuthLost();
      return false;
    }
  }

  Future<Map<String, dynamic>> health(String serverUrl) async {
    try {
      final resp = await _rawDio.get<dynamic>('${normalizeServerUrl(serverUrl)}/api/v1/health');
      return _asMap(resp.data);
    } on DioException catch (e) {
      throw _mapDioError(e);
    }
  }

  Future<Map<String, dynamic>> login({
    required String serverUrl,
    required String username,
    required String password,
    required String deviceId,
    String deviceName = '我的 Android 手机',
    String platform = 'android',
  }) async {
    try {
      final resp = await _rawDio.post<dynamic>(
        '${normalizeServerUrl(serverUrl)}/api/v1/auth/login',
        data: {
          'username': username,
          'password': password,
          'deviceId': deviceId,
          'deviceName': deviceName,
          'platform': platform,
        },
      );
      final data = _asMap(resp.data);
      final access = data['accessToken'] as String?;
      final refresh = data['refreshToken'] as String?;
      if (access == null || refresh == null) {
        throw ApiException(code: 'BAD_RESPONSE', message: '服务器响应异常');
      }
      await store.saveSession(
        serverUrl: normalizeServerUrl(serverUrl),
        accessToken: access,
        refreshToken: refresh,
        username: username,
      );
      await configureBaseUrl();
      return data;
    } on DioException catch (e) {
      throw _mapDioError(e);
    }
  }

  Future<void> logout() async {
    final refresh = await store.refreshToken;
    try {
      await _dio.post<dynamic>('/auth/logout', data: {'refreshToken': refresh});
    } catch (_) {
      // 退出登录即使网络失败也要清理本地 token。
    } finally {
      await store.clearTokens();
    }
  }

  Future<dynamic> get(String path, {Map<String, dynamic>? query}) async {
    try {
      final resp = await _dio.get<dynamic>(path, queryParameters: _cleanQuery(query));
      return resp.data;
    } on DioException catch (e) {
      throw _mapDioError(e);
    }
  }

  Future<dynamic> post(String path, {Object? data}) async {
    try {
      final resp = await _dio.post<dynamic>(path, data: data);
      return resp.data;
    } on DioException catch (e) {
      throw _mapDioError(e);
    }
  }

  Future<dynamic> patch(String path, {Object? data}) async {
    try {
      final resp = await _dio.patch<dynamic>(path, data: data);
      return resp.data;
    } on DioException catch (e) {
      throw _mapDioError(e);
    }
  }

  Future<dynamic> put(String path, {Object? data}) async {
    try {
      final resp = await _dio.put<dynamic>(path, data: data);
      return resp.data;
    } on DioException catch (e) {
      throw _mapDioError(e);
    }
  }

  Future<dynamic> delete(String path, {Object? data, Map<String, dynamic>? query}) async {
    try {
      final resp = await _dio.delete<dynamic>(path, data: data, queryParameters: _cleanQuery(query));
      return resp.data;
    } on DioException catch (e) {
      throw _mapDioError(e);
    }
  }

  Future<List<int>> getBytes(String path, {Map<String, dynamic>? query}) async {
    try {
      final resp = await _dio.get<List<int>>(
        path,
        queryParameters: _cleanQuery(query),
        options: Options(responseType: ResponseType.bytes),
      );
      return resp.data ?? <int>[];
    } on DioException catch (e) {
      throw _mapDioError(e);
    }
  }

  Stream<SseEvent> chatStream({
    String? conversationId,
    required String message,
    required String clientTime,
    String? timezone,
  }) async* {
    late Response<ResponseBody> response;
    try {
      response = await _dio.post<ResponseBody>(
        '/ai/chat',
        data: {
          'conversationId': conversationId,
          'message': message,
          'clientTime': clientTime,
          'timezone': timezone ?? 'Asia/Shanghai',
        },
        options: Options(
          responseType: ResponseType.stream,
          receiveTimeout: const Duration(minutes: 3),
          headers: {'Accept': 'text/event-stream'},
        ),
      );
    } on DioException catch (e) {
      throw await _mapStreamDioError(e);
    }

    final body = response.data;
    if (body == null) return;
    var buffer = '';
    await for (final chunk in body.stream) {
      buffer += utf8.decode(chunk, allowMalformed: true);
      buffer = buffer.replaceAll('\r\n', '\n');
      while (true) {
        final idx = buffer.indexOf('\n\n');
        if (idx < 0) break;
        final block = buffer.substring(0, idx);
        buffer = buffer.substring(idx + 2);
        final event = _parseSseBlock(block);
        if (event != null) yield event;
      }
    }
    if (buffer.trim().isNotEmpty) {
      final event = _parseSseBlock(buffer);
      if (event != null) yield event;
    }
  }

  SseEvent? _parseSseBlock(String block) {
    String? eventName;
    final dataLines = <String>[];
    for (final line in block.split('\n')) {
      if (line.startsWith('event:')) {
        eventName = line.substring(6).trim();
      } else if (line.startsWith('data:')) {
        dataLines.add(line.substring(5).trimLeft());
      }
    }
    if (eventName == null && dataLines.isEmpty) return null;
    final raw = dataLines.join('\n');
    Map<String, dynamic> data;
    try {
      final decoded = jsonDecode(raw);
      data = decoded is Map<String, dynamic> ? decoded : {'value': decoded};
    } catch (_) {
      data = {'raw': raw};
    }
    return SseEvent(eventName ?? 'message', data);
  }

  Future<ApiException> _mapStreamDioError(DioException e) async {
    final response = e.response;
    if (response == null) return _mapDioError(e);
    final data = response.data;
    if (data is ResponseBody) {
      try {
        final bytes = await data.stream.fold<List<int>>(<int>[], (a, b) => a..addAll(b));
        final decoded = jsonDecode(utf8.decode(bytes, allowMalformed: true));
        return _apiExceptionFromBody(response.statusCode, decoded);
      } catch (_) {
        return ApiException(
          statusCode: response.statusCode,
          code: 'AI_UPSTREAM_ERROR',
          message: 'AI 服务暂时不可用，请稍后重试',
        );
      }
    }
    return _apiExceptionFromBody(response.statusCode, data);
  }

  ApiException _mapDioError(DioException e) {
    final response = e.response;
    if (response == null) {
      if (e.type == DioExceptionType.connectionTimeout || e.type == DioExceptionType.receiveTimeout) {
        return ApiException(code: 'NETWORK_TIMEOUT', message: '连接超时，请检查网络或服务器地址');
      }
      return ApiException(code: 'NETWORK_ERROR', message: '无法连接服务器，请检查网络');
    }
    return _apiExceptionFromBody(response.statusCode, response.data);
  }

  ApiException _apiExceptionFromBody(int? status, dynamic body) {
    dynamic decoded = body;
    if (decoded is String) {
      try {
        decoded = jsonDecode(decoded);
      } catch (_) {}
    }
    if (decoded is Map) {
      final err = decoded['error'];
      if (err is Map) {
        return ApiException(
          statusCode: status,
          code: (err['code'] ?? 'UNKNOWN').toString(),
          message: (err['message'] ?? '请求失败').toString(),
          details: err['details'],
        );
      }
    }
    final statusCode = status ?? 0;
    final fallback = switch (statusCode) {
      401 => '登录已失效，请重新登录',
      404 => '资源不存在',
      429 => '操作过于频繁，请稍后再试',
      >= 500 => '服务器暂时不可用，请稍后重试',
      _ => '请求失败（$status）',
    };
    return ApiException(statusCode: status, code: 'HTTP_$status', message: fallback);
  }

  Map<String, dynamic> _asMap(dynamic data) {
    if (data is Map<String, dynamic>) return data;
    if (data is Map) return Map<String, dynamic>.from(data);
    return <String, dynamic>{};
  }

  Map<String, dynamic>? _cleanQuery(Map<String, dynamic>? query) {
    if (query == null) return null;
    final out = <String, dynamic>{};
    query.forEach((k, v) {
      if (v != null && v != '') out[k] = v;
    });
    return out;
  }
}
