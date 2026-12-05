import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'mirror_resolver.dart';

/// 下载失败的统一异常（携带可直接展示给用户的中文说明）。
class DownloadException implements Exception {
  const DownloadException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// 逐行翻译 backend/downloader.py 的网络部分（去掉线程池，改为 Dart 异步并发）：
/// 所有请求统一走「BMCLAPI 镜像优先、官方源兜底」，每个源各重试 2 次并退避，
/// 文件先写 `.part` 再原子改名，失败不会留下半成品。
class Downloader {
  Downloader({
    this.connectTimeout = const Duration(seconds: 10),
    this.readTimeout = const Duration(seconds: 60),
  }) : _client = HttpClient()..connectionTimeout = connectTimeout;

  final Duration connectTimeout;
  final Duration readTimeout;
  final HttpClient _client;

  static const String _userAgent = 'ACL+/0.1.0 (Flutter)';
  static const int _attemptsPerUrl = 2;

  /// 下载并落盘：镜像优先 + 逐源重试；全部失败才抛最后一个异常。
  Future<void> downloadFile(String url, File dest) async {
    await dest.parent.create(recursive: true);
    Object? lastError;
    for (final String candidate in MirrorResolver.candidates(url)) {
      for (int attempt = 0; attempt < _attemptsPerUrl; attempt++) {
        try {
          await _streamTo(candidate, dest);
          return;
        } catch (error) {
          lastError = error;
          // 对齐 Python：0.5s × 次数 的退避
          await Future<void>.delayed(
            Duration(milliseconds: 500 * (attempt + 1)),
          );
        }
      }
    }
    throw DownloadException('下载失败：$url（$lastError）');
  }

  /// GET 文本：镜像优先 + 重试（maven-metadata、加载器版本列表等）。
  Future<String> fetchText(
    String url, {
    Duration timeout = const Duration(seconds: 30),
    Map<String, String>? headers,
  }) async {
    Object? lastError;
    for (final String candidate in MirrorResolver.candidates(url)) {
      for (int attempt = 0; attempt < _attemptsPerUrl; attempt++) {
        try {
          final HttpClientRequest request = await _client
              .getUrl(Uri.parse(candidate))
              .timeout(connectTimeout);
          request.headers.set(HttpHeaders.userAgentHeader, _userAgent);
          headers?.forEach(request.headers.set);
          final HttpClientResponse response =
              await request.close().timeout(timeout);
          if (response.statusCode != HttpStatus.ok) {
            await response.drain<void>();
            throw HttpException(
              'HTTP ${response.statusCode}',
              uri: Uri.parse(candidate),
            );
          }
          return await utf8.decoder.bind(response).join().timeout(timeout);
        } catch (error) {
          lastError = error;
          await Future<void>.delayed(
            Duration(milliseconds: 500 * (attempt + 1)),
          );
        }
      }
    }
    throw DownloadException('请求失败：$url（$lastError）');
  }

  /// GET JSON 任意根节点（数组 / 对象）；版本清单、版本 JSON、加载器列表都用它。
  Future<Object?> fetchJsonValue(
    String url, {
    Duration timeout = const Duration(seconds: 30),
    Map<String, String>? headers,
  }) async {
    final String body =
        await fetchText(url, timeout: timeout, headers: headers);
    return jsonDecode(body);
  }

  /// GET JSON 对象（老接口保持只接受 Map，避免调用方额外判空）。
  Future<Map<String, dynamic>> fetchJson(
    String url, {
    Duration timeout = const Duration(seconds: 30),
  }) async {
    final Object? decoded = await fetchJsonValue(url, timeout: timeout);
    if (decoded is Map) return Map<String, dynamic>.from(decoded);
    throw DownloadException('请求失败：$url（JSON 根节点不是对象）');
  }

  /// 释放连接池（应用退出 / 安装结束后调用）。
  void close() {
    _client.close(force: true);
  }

  Future<void> _streamTo(String url, File dest) async {
    final File tmp = File('${dest.path}.part');
    final HttpClientRequest request =
        await _client.getUrl(Uri.parse(url)).timeout(connectTimeout);
    request.headers.set(HttpHeaders.userAgentHeader, _userAgent);
    final HttpClientResponse response =
        await request.close().timeout(readTimeout);
    if (response.statusCode != HttpStatus.ok) {
      await response.drain<void>();
      throw HttpException(
        'HTTP ${response.statusCode}',
        uri: Uri.parse(url),
      );
    }

    final IOSink sink = tmp.openWrite();
    Object? failure;
    StackTrace? failureTrace;
    try {
      await for (final List<int> chunk in response.timeout(readTimeout)) {
        sink.add(chunk);
      }
      await sink.flush();
    } catch (error, stackTrace) {
      failure = error;
      failureTrace = stackTrace;
    }
    try {
      await sink.close();
    } catch (error) {
      failure ??= error;
      failureTrace ??= StackTrace.current;
    }

    if (failure != null) {
      try {
        if (await tmp.exists()) await tmp.delete();
      } catch (_) {
        // 清理临时文件失败不覆盖原始错误
      }
      Error.throwWithStackTrace(failure, failureTrace!);
    }

    // Windows 上目标已存在时 rename 可能失败，先删除旧文件
    if (await dest.exists()) await dest.delete();
    await tmp.rename(dest.path);
  }
}
