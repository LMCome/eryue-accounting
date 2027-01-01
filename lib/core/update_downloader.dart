import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

/// 下载线路探测结果（与 Clash 定制版更新器同一思路：先测速排序，再选最快源下载）。
class DownloadSource {
  const DownloadSource({
    required this.url,
    required this.speedBps,
    required this.supportsRange,
    required this.total,
  });

  final String url;
  final int speedBps;
  final bool supportsRange;
  final int total;
}

class UpdateDownloadException implements Exception {
  const UpdateDownloadException(this.message);
  final String message;
  @override
  String toString() => message;
}

class _ProgressTracker {
  _ProgressTracker(this.total, this.onProgress);
  final int total;
  final void Function(int received, int total) onProgress;
  final Stopwatch _clock = Stopwatch()..start();
  int received = 0;
  int _lastEmit = 0;

  void add(int bytes) {
    received += bytes;
    _emit(false);
  }

  void reset() {
    received = 0;
    _emit(true);
  }

  void complete() => _emit(true);

  void _emit(bool force) {
    final now = _clock.elapsedMilliseconds;
    if (!force && received < total && now - _lastEmit < 120) return;
    _lastEmit = now;
    onProgress(received, total);
  }
}

/// 纯 Dart 的 APK 下载器（不依赖 Flutter），便于独立测试。
/// 1. 并发探测各线路速度（读取前 256 KB，带超时）
/// 2. 总大小 >= 4 MB 时走 4 段并行 Range 下载，慢源自动切换
/// 3. 任一段退化为单线程兜底
class UpdateDownloader {
  static const int _probeBytes = 256 * 1024;
  static const Duration _probeTimeout = Duration(milliseconds: 3500);
  static const int _partCount = 4;
  static const int _minParallelTotal = 4 * 1024 * 1024;
  static const int _slowWindowMs = 8000;
  static const int _minPartSpeedBps = 20 * 1024;
  static const String _userAgent = 'eryue-accounting-updater';

  static final RegExp _contentRangeRe = RegExp(r'^bytes\s+(\d+)-(\d+)/(\d+|\*)$', caseSensitive: false);

  static Future<List<DownloadSource>> probeSources(List<String> urls, {int expectedSize = 0}) async {
    final results = await Future.wait(urls.map((u) => _probeSource(u, expectedSize)));
    final usable = results.whereType<DownloadSource>().toList()
      ..sort((a, b) => b.speedBps.compareTo(a.speedBps));
    return usable;
  }

  static Future<DownloadSource?> _probeSource(String url, int expectedSize) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 4)
      ..idleTimeout = const Duration(seconds: 5)
      ..autoUncompress = false;
    StreamSubscription<List<int>>? sub;
    Timer? timer;
    try {
      final req = await client.getUrl(Uri.parse(url)).timeout(const Duration(seconds: 4));
      req.followRedirects = true;
      req.maxRedirects = 5;
      req.headers.set(HttpHeaders.userAgentHeader, _userAgent);
      req.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
      req.headers.set(HttpHeaders.rangeHeader, 'bytes=0-${_probeBytes - 1}');
      final resp = await req.close().timeout(const Duration(seconds: 4));
      if (resp.statusCode != 200 && resp.statusCode != 206) {
        await resp.drain<void>();
        return null;
      }
      final contentType = resp.headers.contentType?.mimeType ?? '';
      if (contentType.contains('text/html')) {
        await resp.drain<void>();
        return null;
      }
      int total;
      if (resp.statusCode == 206) {
        final range = _parseContentRange(resp.headers.value(HttpHeaders.contentRangeHeader));
        if (range == null || range.start != 0) return null;
        total = range.total;
      } else {
        total = resp.contentLength;
      }
      if (expectedSize > 0 && total > 0 && total != expectedSize) return null;

      final sw = Stopwatch()..start();
      final prefix = <int>[];
      final done = Completer<void>();
      var received = 0;
      timer = Timer(_probeTimeout, () {
        if (!done.isCompleted) done.complete();
      });
      sub = resp.listen(
        (chunk) {
          if (received >= _probeBytes) return;
          final take = math.min(chunk.length, _probeBytes - received);
          if (take > 0) {
            if (prefix.length < 4) {
              prefix.addAll(chunk.take(math.min(4 - prefix.length, take)));
            }
            received += take;
          }
          if (received >= _probeBytes && !done.isCompleted) {
            done.complete();
          }
        },
        onDone: () {
          if (!done.isCompleted) done.complete();
        },
        onError: (_) {
          if (!done.isCompleted) done.complete();
        },
        cancelOnError: true,
      );
      await done.future;
      timer.cancel();
      await sub.cancel();
      sub = null;

      if (received <= 0 || prefix.length < 4) return null;
      final isZip = prefix[0] == 0x50 && prefix[1] == 0x4B && prefix[2] == 0x03 && prefix[3] == 0x04;
      if (!isZip) return null;
      final elapsedMs = math.max(1, sw.elapsedMilliseconds);
      final speed = received * 1000 ~/ elapsedMs;
      return DownloadSource(
        url: url,
        speedBps: speed,
        supportsRange: resp.statusCode == 206,
        total: total > 0 ? total : expectedSize,
      );
    } catch (_) {
      return null;
    } finally {
      timer?.cancel();
      await sub?.cancel();
      client.close(force: true);
    }
  }

  /// 下载到 [tmpPath]，成功后文件大小应为 total（若 total > 0）。失败抛 [UpdateDownloadException]。
  static Future<void> download({
    required List<String> urls,
    required String tmpPath,
    required int expectedSize,
    required void Function(int received, int total) onProgress,
  }) async {
    final sources = await probeSources(urls, expectedSize: expectedSize);
    if (sources.isEmpty) {
      throw const UpdateDownloadException('没有可用的下载线路，请检查网络后重试');
    }
    final total = expectedSize > 0 ? expectedSize : sources.first.total;
    final tracker = _ProgressTracker(total > 0 ? total : 0, onProgress);
    final tmpFile = File(tmpPath);
    if (await tmpFile.exists()) await tmpFile.delete();

    var ok = false;
    final rangeSources = sources
        .where((s) => s.supportsRange && (total <= 0 || s.total <= 0 || s.total == total))
        .toList();
    if (rangeSources.isNotEmpty && total >= _minParallelTotal) {
      ok = await _downloadParallel(rangeSources, total, tmpPath, tracker);
    }
    if (!ok) {
      await _deleteIfExists(tmpPath);
      tracker.reset();
      ok = await _downloadSingle(sources, total, tmpPath, tracker);
    }
    if (!ok) {
      await _deleteIfExists(tmpPath);
      throw const UpdateDownloadException('下载失败，请检查网络后点击重试');
    }
    tracker.complete();
  }

  static Future<bool> _downloadParallel(
    List<DownloadSource> sources,
    int total,
    String tmpPath,
    _ProgressTracker tracker,
  ) async {
    final dir = Directory('$tmpPath.parts');
    try {
      if (await dir.exists()) await dir.delete(recursive: true);
      await dir.create(recursive: true);
      final partFutures = <Future<bool>>[];
      for (var i = 0; i < _partCount; i++) {
        final start = total * i ~/ _partCount;
        final endExclusive = total * (i + 1) ~/ _partCount;
        partFutures.add(_downloadPart(
          sources: sources,
          start: start,
          endExclusive: endExclusive,
          total: total,
          partFile: File('${dir.path}/part-$i'),
          tracker: tracker,
        ));
      }
      final results = await Future.wait(partFutures);
      if (!results.every((e) => e)) return false;
      final out = await File(tmpPath).open(mode: FileMode.write);
      try {
        for (var i = 0; i < _partCount; i++) {
          final start = total * i ~/ _partCount;
          final endExclusive = total * (i + 1) ~/ _partCount;
          final expectedLength = endExclusive - start;
          final part = File('${dir.path}/part-$i');
          if (expectedLength <= 0) continue;
          if (!await part.exists() || await part.length() != expectedLength) return false;
          final input = await part.open(mode: FileMode.read);
          try {
            while (true) {
              final chunk = await input.read(64 * 1024);
              if (chunk.isEmpty) break;
              await out.writeFrom(chunk);
            }
          } finally {
            await input.close();
          }
        }
      } finally {
        await out.close();
      }
      final len = await File(tmpPath).length();
      return total <= 0 || len == total;
    } catch (_) {
      return false;
    } finally {
      try {
        if (await dir.exists()) await dir.delete(recursive: true);
      } catch (_) {}
    }
  }

  static Future<bool> _downloadPart({
    required List<DownloadSource> sources,
    required int start,
    required int endExclusive,
    required int total,
    required File partFile,
    required _ProgressTracker tracker,
  }) async {
    final segmentLength = endExclusive - start;
    if (segmentLength <= 0) return true;
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 6)
      ..idleTimeout = const Duration(seconds: 15)
      ..autoUncompress = false;
    RandomAccessFile? raf;
    var written = 0;
    var sourceIndex = 0;
    var slowSwitches = 0;
    var failuresWithoutProgress = 0;
    var lastFailureWritten = -1;
    try {
      await partFile.create(recursive: true);
      raf = await partFile.open(mode: FileMode.write);
      while (written < segmentLength) {
        final source = sources[sourceIndex % sources.length];
        final requestStart = start + written;
        final requestEnd = endExclusive - 1;
        var progressedThisAttempt = false;
        HttpException? attemptError;
        try {
          final req = await client
              .getUrl(Uri.parse(source.url))
              .timeout(const Duration(seconds: 8));
          req.followRedirects = true;
          req.maxRedirects = 5;
          req.headers.set(HttpHeaders.userAgentHeader, _userAgent);
          req.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
          req.headers.set(HttpHeaders.rangeHeader, 'bytes=$requestStart-$requestEnd');
          final resp = await req.close().timeout(const Duration(seconds: 10));
          if (resp.statusCode != 206) {
            await resp.drain<void>();
            throw HttpException('Expected 206 but got ${resp.statusCode}');
          }
          final range = _parseContentRange(resp.headers.value(HttpHeaders.contentRangeHeader));
          if (range == null || range.start != requestStart) {
            throw const HttpException('Bad Content-Range start');
          }
          if (range.end > requestEnd) throw const HttpException('Bad Content-Range end');
          if (range.total > 0 && total > 0 && range.total != total) {
            throw const HttpException('Content-Range size mismatch');
          }
          var windowStart = DateTime.now().millisecondsSinceEpoch;
          var windowBytes = 0;
          await for (final chunk in resp.timeout(const Duration(seconds: 20))) {
            if (written >= segmentLength) break;
            final take = math.min(chunk.length, segmentLength - written);
            if (take <= 0) continue;
            await raf.writeFrom(chunk, 0, take);
            written += take;
            tracker.add(take);
            progressedThisAttempt = true;
            windowBytes += take;
            failuresWithoutProgress = 0;
            final now = DateTime.now().millisecondsSinceEpoch;
            if (now - windowStart >= _slowWindowMs) {
              final speed = windowBytes * 1000 ~/ (now - windowStart);
              if (speed < _minPartSpeedBps && slowSwitches < sources.length - 1) {
                slowSwitches++;
                sourceIndex++;
                throw const HttpException('Slow source, switching');
              }
              windowStart = now;
              windowBytes = 0;
            }
          }
          if (written < segmentLength) {
            throw const HttpException('Connection ended early');
          }
        } catch (e) {
          attemptError = e is HttpException ? e : HttpException(e.toString());
        }
        if (written >= segmentLength) return true;
        if (progressedThisAttempt) {
          lastFailureWritten = written;
          failuresWithoutProgress = 0;
        } else {
          if (written == lastFailureWritten) {
            failuresWithoutProgress++;
          } else {
            lastFailureWritten = written;
            failuresWithoutProgress = 1;
          }
          if (failuresWithoutProgress >= sources.length) {
            return false;
          }
        }
        if (attemptError != null && !attemptError.message.contains('Slow source')) {
          sourceIndex++;
        }
      }
      return true;
    } catch (_) {
      return false;
    } finally {
      try {
        await raf?.close();
      } catch (_) {}
      client.close(force: true);
    }
  }

  static Future<bool> _downloadSingle(
    List<DownloadSource> sources,
    int total,
    String tmpPath,
    _ProgressTracker tracker,
  ) async {
    for (final source in sources) {
      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 6)
        ..idleTimeout = const Duration(seconds: 15)
        ..autoUncompress = false;
      RandomAccessFile? raf;
      try {
        final tmp = File(tmpPath);
        if (await tmp.exists()) await tmp.delete();
        final req = await client.getUrl(Uri.parse(source.url)).timeout(const Duration(seconds: 8));
        req.followRedirects = true;
        req.maxRedirects = 5;
        req.headers.set(HttpHeaders.userAgentHeader, _userAgent);
        req.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
        final resp = await req.close().timeout(const Duration(seconds: 10));
        if (resp.statusCode != 200) {
          await resp.drain<void>();
          continue;
        }
        final contentLength = resp.contentLength;
        if (total > 0 && contentLength > 0 && contentLength != total) continue;
        raf = await tmp.open(mode: FileMode.write);
        tracker.reset();
        var written = 0;
        await for (final chunk in resp.timeout(const Duration(seconds: 20))) {
          await raf.writeFrom(chunk);
          written += chunk.length;
          tracker.add(chunk.length);
          if (total > 0 && written > total) throw const HttpException('Too much data');
        }
        await raf.close();
        raf = null;
        if (total > 0 ? written == total : written > 0) return true;
      } catch (_) {
        try {
          await raf?.close();
        } catch (_) {}
      } finally {
        client.close(force: true);
      }
    }
    return false;
  }

  static Future<void> _deleteIfExists(String path) async {
    try {
      final f = File(path);
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }

  static _ContentRange? _parseContentRange(String? header) {
    if (header == null) return null;
    final m = _contentRangeRe.firstMatch(header.trim());
    if (m == null) return null;
    final start = int.tryParse(m.group(1)!);
    final end = int.tryParse(m.group(2)!);
    final totalText = m.group(3)!;
    final total = totalText == '*' ? -1 : int.tryParse(totalText);
    if (start == null || end == null || total == null || start < 0 || end < start) return null;
    return _ContentRange(start, end, total);
  }
}

class _ContentRange {
  const _ContentRange(this.start, this.end, this.total);
  final int start;
  final int end;
  final int total;
}
