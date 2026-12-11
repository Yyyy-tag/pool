import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../core/constants.dart';
import '../models/hub_models.dart';

class AppUpdateRoute {
  final String label;
  final String url;

  const AppUpdateRoute({required this.label, required this.url});
}

class AppUpdateProgress {
  final int receivedBytes;
  final int totalBytes;
  final double bytesPerSecond;
  final String routeLabel;
  final int routeIndex;
  final int routeCount;
  final bool switchingRoute;

  const AppUpdateProgress({
    required this.receivedBytes,
    required this.totalBytes,
    this.bytesPerSecond = 0,
    this.routeLabel = '',
    this.routeIndex = 0,
    this.routeCount = 1,
    this.switchingRoute = false,
  });

  double? get fraction {
    if (totalBytes <= 0) return null;
    return (receivedBytes / totalBytes).clamp(0.0, 1.0);
  }

  int? get percent {
    final f = fraction;
    if (f == null) return null;
    return (f * 100).round().clamp(0, 100);
  }

  String get formattedSizeProgress {
    final rec = formatBytes(receivedBytes);
    if (totalBytes > 0) {
      return '$rec / ${formatBytes(totalBytes)}';
    }
    return rec;
  }

  String get formattedSpeed {
    if (bytesPerSecond <= 1024) return '';
    return '${formatBytes(bytesPerSecond.round())}/s';
  }

  static String formatBytes(int bytes) {
    if (bytes < 0) return '0 B';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(0)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
}

enum AppUpdateDownloadStatus { success, cancelled, failed }

class AppUpdateDownloadResult {
  final AppUpdateDownloadStatus status;
  final String? filePath;
  final int fileSize;
  final bool fromCache;
  final String routeLabel;
  final String errorMessage;

  const AppUpdateDownloadResult._({
    required this.status,
    this.filePath,
    this.fileSize = 0,
    this.fromCache = false,
    this.routeLabel = '',
    this.errorMessage = '',
  });

  factory AppUpdateDownloadResult.success({
    required String filePath,
    required int fileSize,
    bool fromCache = false,
    String routeLabel = '',
  }) =>
      AppUpdateDownloadResult._(
        status: AppUpdateDownloadStatus.success,
        filePath: filePath,
        fileSize: fileSize,
        fromCache: fromCache,
        routeLabel: routeLabel,
      );

  factory AppUpdateDownloadResult.cancelled() =>
      const AppUpdateDownloadResult._(status: AppUpdateDownloadStatus.cancelled);

  factory AppUpdateDownloadResult.failed(String message) =>
      AppUpdateDownloadResult._(
        status: AppUpdateDownloadStatus.failed,
        errorMessage: message,
      );

  bool get isSuccess => status == AppUpdateDownloadStatus.success;
  bool get isCancelled => status == AppUpdateDownloadStatus.cancelled;
}

enum AppInstallStatus {
  launched,
  permissionRequired,
  invalidFile,
  unsupported,
  error,
}

class AppInstallResult {
  final AppInstallStatus status;
  final String message;

  const AppInstallResult({required this.status, this.message = ''});

  bool get isLaunched => status == AppInstallStatus.launched;
  bool get needsPermission => status == AppInstallStatus.permissionRequired;
}

class CachedApkInfo {
  final String filePath;
  final int fileSize;

  const CachedApkInfo({required this.filePath, required this.fileSize});
}

/// Handles Android in-app APK downloading (mirror + automatic fallback,
/// ZIP/APK magic-byte & size verification, local cache reuse) and hands off
/// to the system PackageInstaller via `cn.edu.hbwe.shuichi/updater`.
class AppUpdateService {
  static const MethodChannel _channel =
      MethodChannel('cn.edu.hbwe.shuichi/updater');

  static const int defaultMinValidApkBytes = 512 * 1024;

  final Dio _dio;
  final Future<Directory> Function() _updatesDirProvider;
  final int minValidApkBytes;
  final bool? isAndroidOverride;
  final MethodChannel _updaterChannel;

  AppUpdateService({
    Dio? dio,
    Future<Directory> Function()? updatesDirProvider,
    this.minValidApkBytes = defaultMinValidApkBytes,
    this.isAndroidOverride,
    MethodChannel? updaterChannel,
  })  : _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 12),
                receiveTimeout: const Duration(seconds: 45),
                sendTimeout: const Duration(seconds: 12),
                followRedirects: true,
                maxRedirects: 8,
                headers: const {
                  'Accept':
                      'application/vnd.android.package-archive, application/octet-stream, */*',
                  'User-Agent': 'ShuichiApp/${JwxtConstants.appVersion}',
                },
              ),
            ),
        _updatesDirProvider = updatesDirProvider ?? _defaultUpdatesDir,
        _updaterChannel = updaterChannel ?? _channel;

  bool get supportsInAppInstall => isAndroidOverride ?? Platform.isAndroid;

  static Future<Directory> _defaultUpdatesDir() async {
    final tmp = await getTemporaryDirectory();
    final dir = Directory('${tmp.path}${Platform.pathSeparator}shuichi_updates');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// Returns true if [rawUrl] points directly to a downloadable `.apk` file.
  static bool isDirectApkUrl(String rawUrl) {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) return false;
    final uri = Uri.tryParse(trimmed);
    if (uri == null ||
        (uri.scheme != 'https' && uri.scheme != 'http') ||
        uri.host.isEmpty) {
      return false;
    }
    final pathLower = uri.path.toLowerCase();
    if (pathLower.endsWith('.apk')) return true;
    final withoutQuery = trimmed.split('?').first.split('#').first.toLowerCase();
    return withoutQuery.endsWith('.apk');
  }

  /// Builds ordered candidate direct-APK download routes (mirror first, then
  /// original GitHub / direct URL fallback).
  static List<AppUpdateRoute> buildCandidateRoutes(AppReleaseInfo release) {
    final routes = <AppUpdateRoute>[];
    final seen = <String>{};

    void addIfApk(String label, String url) {
      final clean = url.trim();
      if (clean.isEmpty || seen.contains(clean) || !isDirectApkUrl(clean)) {
        return;
      }
      seen.add(clean);
      routes.add(AppUpdateRoute(label: label, url: clean));
    }

    addIfApk('国内镜像加速', release.mirrorUrl);
    addIfApk(
      routes.isEmpty ? '官方直链' : 'GitHub 原链',
      release.downloadUrl,
    );
    return routes;
  }

  static String apkFileNameFor(String version) {
    final clean = version
        .trim()
        .replaceFirst(RegExp(r'^[vV]'), '')
        .replaceAll(RegExp(r'[^0-9A-Za-z._-]'), '_');
    return 'shuichi-v${clean.isEmpty ? 'latest' : clean}.apk';
  }

  /// Verifies the file exists, exceeds minimum APK size, and starts with ZIP
  /// local file header magic bytes (`PK\x03\x04`).
  Future<bool> isValidApkFile(File file) async {
    try {
      if (!await file.exists()) return false;
      final len = await file.length();
      if (len < minValidApkBytes) return false;
      final raf = await file.open();
      try {
        final header = await raf.read(4);
        return header.length == 4 &&
            header[0] == 0x50 &&
            header[1] == 0x4B &&
            header[2] == 0x03 &&
            header[3] == 0x04;
      } finally {
        await raf.close();
      }
    } catch (_) {
      return false;
    }
  }

  /// Returns cached APK metadata if a verified installer for [release] already
  /// exists locally.
  Future<CachedApkInfo?> findCachedApk(AppReleaseInfo release) async {
    try {
      final dir = await _updatesDirProvider();
      final file =
          File('${dir.path}${Platform.pathSeparator}${apkFileNameFor(release.version)}');
      if (await isValidApkFile(file)) {
        return CachedApkInfo(
          filePath: file.path,
          fileSize: await file.length(),
        );
      }
    } catch (_) {}
    return null;
  }

  Future<void> _cleanupOtherApks(Directory dir, String keepFileName) async {
    try {
      if (!await dir.exists()) return;
      await for (final entity in dir.list()) {
        if (entity is! File) continue;
        final name = entity.uri.pathSegments.isNotEmpty
            ? entity.uri.pathSegments.last
            : '';
        if (name != keepFileName &&
            (name.endsWith('.apk') || name.endsWith('.part'))) {
          try {
            await entity.delete();
          } catch (_) {}
        }
      }
    } catch (_) {}
  }

  /// Removes stale downloaded APKs whose version is <= [currentVersion] as well
  /// as leftover `.part` files, reclaiming ~20 MB right after an upgrade.
  Future<void> cleanupOutdatedApks({
    String currentVersion = JwxtConstants.appVersion,
  }) async {
    try {
      final dir = await _updatesDirProvider();
      if (!await dir.exists()) return;
      await for (final entity in dir.list()) {
        if (entity is! File) continue;
        final name = entity.uri.pathSegments.isNotEmpty
            ? entity.uri.pathSegments.last
            : '';
        if (name.endsWith('.part')) {
          try {
            await entity.delete();
          } catch (_) {}
          continue;
        }
        final match = RegExp(r'^shuichi-v(.+)\.apk$').firstMatch(name);
        if (match != null) {
          final apkVer = match.group(1) ?? '';
          if (compareAppVersions(apkVer, currentVersion) <= 0) {
            try {
              await entity.delete();
            } catch (_) {}
          }
        }
      }
    } catch (_) {}
  }

  /// Downloads the release APK with automatic fallback across candidate routes,
  /// smooth download speed reporting, integrity validation, and local cache
  /// reuse.
  Future<AppUpdateDownloadResult> downloadApk(
    AppReleaseInfo release, {
    required void Function(AppUpdateProgress progress) onProgress,
    CancelToken? cancelToken,
    bool forceRedownload = false,
  }) async {
    final routes = buildCandidateRoutes(release);
    if (routes.isEmpty) {
      return AppUpdateDownloadResult.failed('当前版本未提供安装包直链，请使用浏览器下载');
    }

    if (!forceRedownload) {
      final cached = await findCachedApk(release);
      if (cached != null) {
        onProgress(
          AppUpdateProgress(
            receivedBytes: cached.fileSize,
            totalBytes: cached.fileSize,
            routeLabel: '本地缓存',
            routeIndex: 0,
            routeCount: routes.length,
          ),
        );
        return AppUpdateDownloadResult.success(
          filePath: cached.filePath,
          fileSize: cached.fileSize,
          fromCache: true,
          routeLabel: '本地缓存',
        );
      }
    }

    final dir = await _updatesDirProvider();
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    final fileName = apkFileNameFor(release.version);
    final targetPath = '${dir.path}${Platform.pathSeparator}$fileName';
    final partPath = '$targetPath.part';

    String lastError = '下载失败，请检查网络后重试';

    for (int i = 0; i < routes.length; i++) {
      if (cancelToken?.isCancelled == true) {
        return AppUpdateDownloadResult.cancelled();
      }
      final route = routes[i];
      onProgress(
        AppUpdateProgress(
          receivedBytes: 0,
          totalBytes: -1,
          routeLabel: route.label,
          routeIndex: i,
          routeCount: routes.length,
          switchingRoute: i > 0,
        ),
      );

      final partFile = File(partPath);
      if (await partFile.exists()) {
        try {
          await partFile.delete();
        } catch (_) {}
      }

      int expectedTotal = -1;
      int lastSampleBytes = 0;
      DateTime lastSampleAt = DateTime.now();
      DateTime lastEmitAt = DateTime.fromMillisecondsSinceEpoch(0);
      double smoothedSpeed = 0;

      try {
        final response = await _dio.download(
          route.url,
          partPath,
          cancelToken: cancelToken,
          deleteOnError: true,
          options: Options(
            responseType: ResponseType.stream,
            followRedirects: true,
            maxRedirects: 8,
            validateStatus: (code) => code != null && code >= 200 && code < 300,
          ),
          onReceiveProgress: (received, total) {
            if (total > 0) expectedTotal = total;
            final now = DateTime.now();
            final sampleMs = now.difference(lastSampleAt).inMilliseconds;
            if (sampleMs >= 450) {
              final delta = (received - lastSampleBytes).clamp(0, received);
              final instantSpeed = delta * 1000.0 / sampleMs;
              smoothedSpeed = smoothedSpeed <= 0
                  ? instantSpeed
                  : (smoothedSpeed * 0.65 + instantSpeed * 0.35);
              lastSampleBytes = received;
              lastSampleAt = now;
            }

            final emitMs = now.difference(lastEmitAt).inMilliseconds;
            final isComplete = total > 0 && received >= total;
            if (emitMs >= 100 || isComplete) {
              lastEmitAt = now;
              onProgress(
                AppUpdateProgress(
                  receivedBytes: received,
                  totalBytes: total,
                  bytesPerSecond: smoothedSpeed,
                  routeLabel: route.label,
                  routeIndex: i,
                  routeCount: routes.length,
                ),
              );
            }
          },
        );

        final contentType =
            (response.headers.value(Headers.contentTypeHeader) ?? '')
                .toLowerCase();
        if (contentType.contains('text/html') ||
            contentType.contains('application/json')) {
          throw DioException(
            requestOptions: response.requestOptions,
            message: '镜像返回异常页面',
          );
        }

        if (!await isValidApkFile(partFile)) {
          throw DioException(
            requestOptions: response.requestOptions,
            message: '安装包校验未通过',
          );
        }

        final actualSize = await partFile.length();
        if (expectedTotal > 0 && actualSize != expectedTotal) {
          throw DioException(
            requestOptions: response.requestOptions,
            message: '安装包下载不完整',
          );
        }

        final targetFile = File(targetPath);
        if (await targetFile.exists()) {
          await targetFile.delete();
        }
        await partFile.rename(targetPath);
        await _cleanupOtherApks(dir, fileName);

        onProgress(
          AppUpdateProgress(
            receivedBytes: actualSize,
            totalBytes: actualSize,
            bytesPerSecond: smoothedSpeed,
            routeLabel: route.label,
            routeIndex: i,
            routeCount: routes.length,
          ),
        );

        return AppUpdateDownloadResult.success(
          filePath: targetPath,
          fileSize: actualSize,
          fromCache: false,
          routeLabel: route.label,
        );
      } on DioException catch (e) {
        if (await partFile.exists()) {
          try {
            await partFile.delete();
          } catch (_) {}
        }
        if (CancelToken.isCancel(e) || cancelToken?.isCancelled == true) {
          return AppUpdateDownloadResult.cancelled();
        }
        lastError = _friendlyDioError(e, route.label);
      } catch (_) {
        if (await partFile.exists()) {
          try {
            await partFile.delete();
          } catch (_) {}
        }
        if (cancelToken?.isCancelled == true) {
          return AppUpdateDownloadResult.cancelled();
        }
        lastError = '${route.label}下载失败';
      }
    }

    return AppUpdateDownloadResult.failed(
      routes.length > 1
          ? '加速镜像与直连线路均下载失败（$lastError），可重试或改用浏览器下载'
          : '$lastError，请重试或改用浏览器下载',
    );
  }

  static String _friendlyDioError(DioException e, String routeLabel) {
    switch (e.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.sendTimeout:
        return '$routeLabel连接超时';
      case DioExceptionType.connectionError:
        return '$routeLabel无法连接';
      case DioExceptionType.badResponse:
        final code = e.response?.statusCode;
        return code != null ? '$routeLabel返回 HTTP $code' : '$routeLabel响应异常';
      default:
        final msg = (e.message ?? '').trim();
        return msg.isNotEmpty ? msg : '$routeLabel下载异常';
    }
  }

  Future<bool> canRequestPackageInstalls() async {
    if (!supportsInAppInstall) return false;
    try {
      final ok = await _updaterChannel
          .invokeMethod<bool>('canRequestPackageInstalls');
      return ok == true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> openInstallPermissionSettings() async {
    if (!supportsInAppInstall) return false;
    try {
      final ok = await _updaterChannel
          .invokeMethod<bool>('openInstallPermissionSettings');
      return ok == true;
    } catch (_) {
      return false;
    }
  }

  Future<AppInstallResult> installApk(String filePath) async {
    if (!supportsInAppInstall) {
      return const AppInstallResult(
        status: AppInstallStatus.unsupported,
        message: '当前平台不支持应用内直接安装，请通过浏览器下载',
      );
    }
    try {
      final raw = await _updaterChannel.invokeMethod<dynamic>(
        'installApk',
        {'filePath': filePath},
      );
      if (raw is Map) {
        final statusStr = (raw['status'] ?? '').toString();
        final message = (raw['message'] ?? '').toString();
        return switch (statusStr) {
          'launched' => const AppInstallResult(status: AppInstallStatus.launched),
          'permission_required' => AppInstallResult(
              status: AppInstallStatus.permissionRequired,
              message: message.isNotEmpty ? message : '请先允许「水池」安装应用更新',
            ),
          'invalid_file' => AppInstallResult(
              status: AppInstallStatus.invalidFile,
              message: message.isNotEmpty ? message : '安装包文件损坏，请重新下载',
            ),
          _ => AppInstallResult(
              status: AppInstallStatus.error,
              message: message.isNotEmpty ? message : '拉起安装器失败，请重试',
            ),
        };
      }
      return const AppInstallResult(
        status: AppInstallStatus.error,
        message: '系统安装器返回异常',
      );
    } catch (_) {
      return const AppInstallResult(
        status: AppInstallStatus.error,
        message: '无法调用系统安装器，请改用浏览器下载',
      );
    }
  }
}
