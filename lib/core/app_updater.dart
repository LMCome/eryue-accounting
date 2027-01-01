import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'native_bridge.dart';

/// GitHub 仓库与更新元数据地址（与 Clash 定制版相同的发布思路：
/// Release 存 APK，update 分支的 update.json 存版本/说明/校验信息，国内走 gh-proxy 镜像）。
const String kUpdateRepo = 'LMCome/eryue-accounting';
const List<String> kUpdateMetaUrls = [
  'https://gh-proxy.com/https://raw.githubusercontent.com/$kUpdateRepo/update/update.json',
  'https://ghproxy.net/https://raw.githubusercontent.com/$kUpdateRepo/update/update.json',
  'https://raw.githubusercontent.com/$kUpdateRepo/update/update.json',
];

const String _pendingKey = 'eryue_pending_update_v1';
const String _assetName = 'eryue-accounting.apk';

class UpdateInfo {
  const UpdateInfo({
    required this.versionCode,
    required this.versionName,
    required this.tag,
    required this.asset,
    required this.notes,
    this.sha256 = '',
    this.size = 0,
  });

  final int versionCode;
  final String versionName;
  final String tag;
  final String asset;
  final String notes;
  final String sha256;
  final int size;

  Map<String, dynamic> toJson() => {
        'versionCode': versionCode,
        'versionName': versionName,
        'tag': tag,
        'asset': asset,
        'notes': notes,
        'sha256': sha256,
        'size': size,
      };

  static UpdateInfo? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    final code = (map['versionCode'] as num?)?.toInt() ?? 0;
    final name = (map['versionName'] ?? '').toString().trim();
    final tag = (map['tag'] ?? '').toString().trim();
    final asset = (map['asset'] ?? '').toString().trim();
    final notes = (map['notes'] ?? '').toString();
    var sha = (map['sha256'] ?? '').toString().trim().toLowerCase();
    if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(sha)) sha = '';
    final size = (map['size'] as num?)?.toInt() ?? 0;
    if (code <= 0 || name.isEmpty || tag.isEmpty || asset.isEmpty) return null;
    return UpdateInfo(
      versionCode: code,
      versionName: name,
      tag: tag,
      asset: asset,
      notes: notes,
      sha256: sha,
      size: size < 0 ? 0 : size,
    );
  }

  /// 与 Clash 版一致：先直连 GitHub Release，再走 ghproxy.net / gh-proxy.com 镜像。
  List<String> get downloadUrls {
    final path = '$kUpdateRepo/releases/download/$tag/${asset.isEmpty ? _assetName : asset}';
    return [
      'https://gh-proxy.com/https://github.com/$path',
      'https://ghproxy.net/https://github.com/$path',
      'https://github.com/$path',
    ];
  }

  String get sizeLabel {
    if (size <= 0) return '';
    return '${(size / 1048576).toStringAsFixed(1)} MB';
  }
}

class UpdateCheckResult {
  const UpdateCheckResult({this.info, required this.currentVersionName, required this.currentVersionCode});
  final UpdateInfo? info;
  final String currentVersionName;
  final int currentVersionCode;
}

class UpdateException implements Exception {
  const UpdateException(this.message);
  final String message;
  @override
  String toString() => message;
}

typedef UpdateProgressCallback = void Function(int received, int total);

/// 应用内更新：启动检查一次 → 强制弹窗 → 弹窗内下载（多线路重试）→ 校验 SHA-256 / 包名 / versionCode → 安装。
class AppUpdater {
  AppUpdater._();

  static final Dio _metaDio = Dio(BaseOptions(
    connectTimeout: const Duration(seconds: 6),
    receiveTimeout: const Duration(seconds: 8),
    sendTimeout: const Duration(seconds: 6),
    followRedirects: true,
    responseType: ResponseType.plain,
    validateStatus: (s) => s != null && s >= 200 && s < 300,
  ));

  static Dio _downloadDio() => Dio(BaseOptions(
        connectTimeout: const Duration(seconds: 10),
        receiveTimeout: const Duration(seconds: 40),
        sendTimeout: const Duration(seconds: 10),
        followRedirects: true,
        validateStatus: (s) => s != null && s >= 200 && s < 300,
      ));

  static Future<UpdateInfo?> fetchMeta() async {
    for (final url in kUpdateMetaUrls) {
      try {
        final res = await _metaDio.get<String>(url);
        final raw = res.data;
        if (raw == null || raw.isEmpty || raw.length > 64 * 1024) continue;
        final info = UpdateInfo.fromJson(jsonDecode(raw));
        if (info != null) return info;
      } catch (_) {
        // 换下一条线路
      }
    }
    return null;
  }

  /// 检查是否有新版本；网络失败时会回退到本机已下载且校验通过的待安装包。
  static Future<UpdateCheckResult> checkForUpdate() async {
    final version = await NativeBridge.getVersionInfo();
    final currentCode = (version?['versionCode'] as num?)?.toInt() ?? 0;
    final currentName = version?['versionName']?.toString() ?? '';
    if (currentCode <= 0) {
      return UpdateCheckResult(currentVersionName: currentName, currentVersionCode: currentCode);
    }
    final info = await fetchMeta();
    if (info != null) {
      if (info.versionCode > currentCode) {
        return UpdateCheckResult(info: info, currentVersionName: currentName, currentVersionCode: currentCode);
      }
      await clearPendingIfCovers(currentCode);
      return UpdateCheckResult(currentVersionName: currentName, currentVersionCode: currentCode);
    }
    final pending = await loadPending();
    if (pending != null && pending.info.versionCode > currentCode && await isApkValid(pending.path, pending.info)) {
      return UpdateCheckResult(info: pending.info, currentVersionName: currentName, currentVersionCode: currentCode);
    }
    return UpdateCheckResult(currentVersionName: currentName, currentVersionCode: currentCode);
  }

  static Future<String> _updateDir() async {
    final dir = await getTemporaryDirectory();
    final updateDir = Directory(p.join(dir.path, 'update'));
    if (!await updateDir.exists()) await updateDir.create(recursive: true);
    return updateDir.path;
  }

  static Future<String> targetPath(UpdateInfo info) async {
    final dir = await _updateDir();
    return p.join(dir, 'eryue-accounting-${info.versionCode}.apk');
  }

  static Future<String?> cachedValidPath(UpdateInfo info) async {
    try {
      final path = await targetPath(info);
      if (await isApkValid(path, info)) return path;
    } catch (_) {}
    return null;
  }

  static Future<bool> isApkValid(String path, UpdateInfo info) async {
    try {
      final file = File(path);
      if (!await file.exists()) return false;
      final len = await file.length();
      if (len < 20 * 1024 * 1024) return false;
      if (info.size > 0 && len != info.size) return false;
      if (info.sha256.isNotEmpty) {
        final actual = (await NativeBridge.sha256File(path) ?? '').toLowerCase();
        if (actual != info.sha256) return false;
      }
      final ok = await NativeBridge.verifyApk(path, info.versionCode);
      return ok == true;
    } catch (_) {
      return false;
    }
  }

  static Future<String> downloadApk(
    UpdateInfo info, {
    required UpdateProgressCallback onProgress,
  }) async {
    final cached = await cachedValidPath(info);
    if (cached != null) return cached;

    final dir = await _updateDir();
    final target = p.join(dir, 'eryue-accounting-${info.versionCode}.apk');
    final tmp = p.join(dir, 'download-${info.versionCode}.tmp');
    Object? lastError;

    for (final url in info.downloadUrls) {
      try {
        final tmpFile = File(tmp);
        if (await tmpFile.exists()) await tmpFile.delete();
        final dio = _downloadDio();
        await dio.download(
          url,
          tmp,
          deleteOnError: true,
          options: Options(
            headers: const {'User-Agent': 'eryue-accounting-updater', 'Accept-Encoding': 'identity'},
          ),
          onReceiveProgress: (received, total) {
            final effectiveTotal = total > 0 ? total : info.size;
            onProgress(received, effectiveTotal);
          },
        );
        final downloaded = File(tmp);
        if (!await downloaded.exists()) throw const UpdateException('下载文件不存在');
        if (info.size > 0 && await downloaded.length() != info.size) {
          throw const UpdateException('安装包大小不一致');
        }
        if (info.sha256.isNotEmpty) {
          final actual = (await NativeBridge.sha256File(tmp) ?? '').toLowerCase();
          if (actual != info.sha256) throw const UpdateException('安装包校验失败');
        }
        if (await NativeBridge.verifyApk(tmp, info.versionCode) != true) {
          throw const UpdateException('安装包不是本应用的新版本');
        }
        final existing = File(target);
        if (await existing.exists()) await existing.delete();
        await downloaded.rename(target);
        return target;
      } catch (e) {
        lastError = e;
        try {
          final f = File(tmp);
          if (await f.exists()) await f.delete();
        } catch (_) {}
      }
    }
    if (lastError is UpdateException) throw lastError;
    throw const UpdateException('下载失败，请检查网络后点击重试');
  }

  static Future<void> savePending(UpdateInfo info, String path) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_pendingKey, jsonEncode({'info': info.toJson(), 'path': path}));
  }

  static Future<({UpdateInfo info, String path})?> loadPending() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_pendingKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final info = UpdateInfo.fromJson(decoded['info']);
      final path = decoded['path']?.toString() ?? '';
      if (info == null || path.isEmpty) return null;
      return (info: info, path: path);
    } catch (_) {
      return null;
    }
  }

  static Future<void> clearPending() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_pendingKey);
  }

  static Future<void> clearPendingIfCovers(int currentCode) async {
    final pending = await loadPending();
    if (pending == null) return;
    if (pending.info.versionCode <= currentCode) {
      await clearPending();
      try {
        final f = File(pending.path);
        if (await f.exists()) await f.delete();
      } catch (_) {}
    }
  }
}
