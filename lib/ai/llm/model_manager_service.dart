import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'model_catalog.dart';

/// Explicit lifecycle states for every on-device model artifact.
enum ModelLifecycleState {
  notDownloaded,
  downloading,
  paused,
  downloaded,
  verified,
  installed,
  loaded,
  active,
  failed,
}

/// Persisted + live state of a single model download/installation.
class DownloadTaskSnapshot {
  final String modelId;
  final String url;
  final String? resolvedUrl;
  final String partPath;
  final String targetPath;
  final int downloadedBytes;
  final int totalBytes;
  final String? etag;
  final String? lastModified;
  final ModelLifecycleState state;
  final String? errorMessage;
  final DateTime updatedAt;

  const DownloadTaskSnapshot({
    required this.modelId,
    required this.url,
    this.resolvedUrl,
    required this.partPath,
    required this.targetPath,
    required this.downloadedBytes,
    required this.totalBytes,
    this.etag,
    this.lastModified,
    required this.state,
    this.errorMessage,
    required this.updatedAt,
  });

  double get progress =>
      totalBytes > 0 ? (downloadedBytes / totalBytes).clamp(0.0, 1.0) : 0.0;

  DownloadTaskSnapshot copyWith({
    String? resolvedUrl,
    int? downloadedBytes,
    int? totalBytes,
    String? etag,
    String? lastModified,
    ModelLifecycleState? state,
    String? errorMessage,
    bool clearError = false,
    DateTime? updatedAt,
  }) {
    return DownloadTaskSnapshot(
      modelId: modelId,
      url: url,
      resolvedUrl: resolvedUrl ?? this.resolvedUrl,
      partPath: partPath,
      targetPath: targetPath,
      downloadedBytes: downloadedBytes ?? this.downloadedBytes,
      totalBytes: totalBytes ?? this.totalBytes,
      etag: etag ?? this.etag,
      lastModified: lastModified ?? this.lastModified,
      state: state ?? this.state,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      updatedAt: updatedAt ?? DateTime.now().toUtc(),
    );
  }

  Map<String, dynamic> toJson() => {
        'modelId': modelId,
        'url': url,
        'resolvedUrl': resolvedUrl,
        'partPath': partPath,
        'targetPath': targetPath,
        'downloadedBytes': downloadedBytes,
        'totalBytes': totalBytes,
        'etag': etag,
        'lastModified': lastModified,
        'state': state.name,
        'errorMessage': errorMessage,
        'updatedAt': updatedAt.toUtc().toIso8601String(),
      };

  factory DownloadTaskSnapshot.fromJson(Map<String, dynamic> json) {
    final stateName = json['state'] as String? ?? 'notDownloaded';
    final parsedState = ModelLifecycleState.values.firstWhere(
      (e) => e.name == stateName,
      orElse: () => ModelLifecycleState.notDownloaded,
    );
    return DownloadTaskSnapshot(
      modelId: json['modelId'] as String? ?? '',
      url: json['url'] as String? ?? '',
      resolvedUrl: json['resolvedUrl'] as String?,
      partPath: json['partPath'] as String? ?? '',
      targetPath: json['targetPath'] as String? ?? '',
      downloadedBytes: (json['downloadedBytes'] as num?)?.toInt() ?? 0,
      totalBytes: (json['totalBytes'] as num?)?.toInt() ?? 0,
      etag: json['etag'] as String?,
      lastModified: json['lastModified'] as String?,
      state: parsedState,
      errorMessage: json['errorMessage'] as String?,
      updatedAt: DateTime.tryParse(json['updatedAt'] as String? ?? '') ??
          DateTime.now().toUtc(),
    );
  }
}

class ModelStorageStatus {
  final LocalModelSpec spec;
  final bool isDownloaded;
  final bool isActive;
  final bool isLoaded;
  final int? fileSizeBytes;
  final ModelLifecycleState lifecycleState;
  final DownloadTaskSnapshot? downloadSnapshot;

  const ModelStorageStatus({
    required this.spec,
    required this.isDownloaded,
    required this.isActive,
    this.isLoaded = false,
    this.fileSizeBytes,
    this.lifecycleState = ModelLifecycleState.notDownloaded,
    this.downloadSnapshot,
  });
}

class _ActiveDownloadHandle {
  final String modelId;
  bool pauseRequested = false;
  bool cancelRequested = false;
  http.Client? activeClient;
  StreamSubscription<List<int>>? activeSubscription;
  final Completer<void> abortedSignal = Completer<void>();

  _ActiveDownloadHandle(this.modelId);

  void abort({required bool isPause}) {
    if (isPause) {
      pauseRequested = true;
    } else {
      cancelRequested = true;
    }
    if (!abortedSignal.isCompleted) {
      abortedSignal.complete();
    }
    try {
      activeSubscription?.cancel();
    } catch (_) {}
    try {
      activeClient?.close();
    } catch (_) {}
  }
}

class DownloadAbortedException implements Exception {
  final bool wasPaused;
  final String message;
  DownloadAbortedException(this.message, {required this.wasPaused});
  @override
  String toString() => message;
}

class ModelManagerService extends ChangeNotifier {
  final Future<Directory> Function()? _dirProvider;

  /// Shared active handles keyed by modelId so closing/reopening UI sheets
  /// never loses track of running downloads or leaks locks.
  static final Map<String, _ActiveDownloadHandle> _activeHandles = {};
  static final Map<String, DownloadTaskSnapshot> _liveSnapshots = {};

  static const Duration chunkTimeout = Duration(seconds: 30);
  static const int maxRetries = 3;

  ModelManagerService({Future<Directory> Function()? dirProvider})
      : _dirProvider = dirProvider;

  String? get activeDownloadModelId =>
      _activeHandles.isNotEmpty ? _activeHandles.keys.first : null;

  bool isDownloadingModel(String modelId) => _activeHandles.containsKey(modelId);

  DownloadTaskSnapshot? getLiveSnapshot(String modelId) => _liveSnapshots[modelId];

  Future<Directory> _getModelsDir() async {
    if (_dirProvider != null) {
      final dir = await _dirProvider();
      if (!await dir.exists()) await dir.create(recursive: true);
      return dir;
    }
    final supportDir = await getApplicationSupportDirectory();
    final modelsDir = Directory(p.join(supportDir.path, 'sadid_models'));
    if (!await modelsDir.exists()) {
      await modelsDir.create(recursive: true);
    }
    return modelsDir;
  }

  Future<File> _getConfigFile() async {
    final dir = await _getModelsDir();
    return File(p.join(dir.path, 'model_config.json'));
  }

  Future<Map<String, dynamic>> _readConfig() async {
    try {
      final file = await _getConfigFile();
      if (await file.exists()) {
        return jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      }
    } catch (_) {}
    return {};
  }

  Future<void> _writeConfig(Map<String, dynamic> config) async {
    final file = await _getConfigFile();
    await file.writeAsString(jsonEncode(config));
  }

  Future<String?> getActiveModelId() async {
    final cfg = await _readConfig();
    return cfg['active_model_id'] as String?;
  }

  Future<void> setActiveModel(String modelId) async {
    final cfg = await _readConfig();
    cfg['active_model_id'] = modelId;
    await _writeConfig(cfg);
    notifyListeners();
  }

  Future<String> getModelFilePath(LocalModelSpec spec) async {
    final dir = await _getModelsDir();
    return p.join(dir.path, spec.fileName);
  }

  File _metaFileForTarget(String targetPath) => File('$targetPath.meta.json');
  File _partFileForTarget(String targetPath) => File('$targetPath.part');

  Future<DownloadTaskSnapshot?> readDownloadMetadata(String targetPath) async {
    try {
      final metaFile = _metaFileForTarget(targetPath);
      if (await metaFile.exists()) {
        final raw = jsonDecode(await metaFile.readAsString()) as Map<String, dynamic>;
        return DownloadTaskSnapshot.fromJson(raw);
      }
    } catch (_) {}
    return null;
  }

  Future<void> _saveDownloadMetadata(DownloadTaskSnapshot snapshot) async {
    _liveSnapshots[snapshot.modelId] = snapshot;
    final metaFile = _metaFileForTarget(snapshot.targetPath);
    if (!await metaFile.parent.exists()) {
      await metaFile.parent.create(recursive: true);
    }
    await metaFile.writeAsString(jsonEncode(snapshot.toJson()), flush: true);
    notifyListeners();
  }

  Future<void> _deleteDownloadMetadata(String targetPath, String modelId) async {
    _liveSnapshots.remove(modelId);
    final metaFile = _metaFileForTarget(targetPath);
    if (await metaFile.exists()) {
      try {
        await metaFile.delete();
      } catch (_) {}
    }
    notifyListeners();
  }

  /// Reconciles disk `.part` and `.meta.json` state (e.g. after app restart or crash).
  /// Any task previously marked `downloading` without a live handle becomes `paused`
  /// with `downloadedBytes` synced to the actual `.part` size on disk.
  Future<DownloadTaskSnapshot?> getReconciledSnapshot({
    required String modelId,
    required String url,
    required String targetPath,
    required int fallbackTotalBytes,
  }) async {
    if (_activeHandles.containsKey(modelId) && _liveSnapshots.containsKey(modelId)) {
      return _liveSnapshots[modelId];
    }

    final targetFile = File(targetPath);
    if (await targetFile.exists()) {
      final len = await targetFile.length();
      final meta = await readDownloadMetadata(targetPath);
      return DownloadTaskSnapshot(
        modelId: modelId,
        url: url,
        resolvedUrl: meta?.resolvedUrl,
        partPath: _partFileForTarget(targetPath).path,
        targetPath: targetPath,
        downloadedBytes: len,
        totalBytes: meta?.totalBytes ?? len,
        etag: meta?.etag,
        lastModified: meta?.lastModified,
        state: ModelLifecycleState.installed,
        updatedAt: meta?.updatedAt ?? DateTime.now().toUtc(),
      );
    }

    final partFile = _partFileForTarget(targetPath);
    final meta = await readDownloadMetadata(targetPath);
    final partExists = await partFile.exists();
    final diskBytes = partExists ? await partFile.length() : 0;

    if (!partExists && meta == null) {
      return null;
    }

    var state = meta?.state ?? ModelLifecycleState.paused;
    // If app was killed while downloading, recover cleanly as paused.
    if (state == ModelLifecycleState.downloading && !_activeHandles.containsKey(modelId)) {
      state = diskBytes > 0 ? ModelLifecycleState.paused : ModelLifecycleState.failed;
    }

    if (diskBytes == 0 && state == ModelLifecycleState.paused) {
      state = ModelLifecycleState.notDownloaded;
    }

    final reconciled = DownloadTaskSnapshot(
      modelId: modelId,
      url: url,
      resolvedUrl: meta?.resolvedUrl,
      partPath: partFile.path,
      targetPath: targetPath,
      downloadedBytes: diskBytes,
      totalBytes: (meta != null && meta.totalBytes > 0) ? meta.totalBytes : fallbackTotalBytes,
      etag: meta?.etag,
      lastModified: meta?.lastModified,
      state: state,
      errorMessage: meta?.errorMessage,
      updatedAt: meta?.updatedAt ?? DateTime.now().toUtc(),
    );

    if (meta != null && meta.state == ModelLifecycleState.downloading) {
      await _saveDownloadMetadata(reconciled);
    }
    return reconciled;
  }

  Future<bool> isModelDownloaded(LocalModelSpec spec) async {
    final file = File(await getModelFilePath(spec));
    if (!await file.exists()) return false;
    final len = await file.length();
    if (len <= 50 * 1024 * 1024) return false;
    return await _hasValidGgufHeader(file);
  }

  Future<bool> _hasValidGgufHeader(File file) async {
    try {
      final raf = await file.open();
      final header = await raf.read(4);
      await raf.close();
      return header.length == 4 && String.fromCharCodes(header) == 'GGUF';
    } catch (_) {
      return false;
    }
  }

  Future<List<ModelStorageStatus>> listModelStatuses({String? loadedModelId}) async {
    final activeId = await getActiveModelId();
    final List<ModelStorageStatus> list = [];
    for (final spec in ModelCatalog.all) {
      final path = await getModelFilePath(spec);
      final file = File(path);
      final exists = await file.exists();
      final size = exists ? await file.length() : null;
      final downloaded = exists && (size ?? 0) > 50 * 1024 * 1024 && await _hasValidGgufHeader(file);
      final snap = await getReconciledSnapshot(
        modelId: spec.id,
        url: spec.downloadUrl,
        targetPath: path,
        fallbackTotalBytes: spec.approxSizeMb * 1024 * 1024,
      );

      final isActive = downloaded && activeId == spec.id;
      final isLoaded = downloaded && loadedModelId == spec.id;

      ModelLifecycleState lifecycle;
      if (_activeHandles.containsKey(spec.id)) {
        lifecycle = ModelLifecycleState.downloading;
      } else if (isActive) {
        lifecycle = ModelLifecycleState.active;
      } else if (isLoaded) {
        lifecycle = ModelLifecycleState.loaded;
      } else if (downloaded) {
        lifecycle = ModelLifecycleState.installed;
      } else if (snap != null && snap.downloadedBytes > 0) {
        lifecycle = snap.state == ModelLifecycleState.failed
            ? ModelLifecycleState.failed
            : ModelLifecycleState.paused;
      } else if (snap?.state == ModelLifecycleState.failed) {
        lifecycle = ModelLifecycleState.failed;
      } else {
        lifecycle = ModelLifecycleState.notDownloaded;
      }

      list.add(ModelStorageStatus(
        spec: spec,
        isDownloaded: downloaded,
        isActive: isActive,
        isLoaded: isLoaded,
        fileSizeBytes: size ?? snap?.downloadedBytes,
        lifecycleState: lifecycle,
        downloadSnapshot: snap,
      ));
    }
    return list;
  }

  /// Resolves the active downloaded model, or the adaptive recommended model if already downloaded.
  Future<LocalModelSpec?> resolveReadyModel() async {
    final activeId = await getActiveModelId();
    if (activeId != null) {
      final spec = ModelCatalog.findById(activeId);
      if (spec != null && await isModelDownloaded(spec)) {
        return spec;
      }
    }
    final caps = await ModelCatalog.detectCapabilities();
    final recommended = ModelCatalog.selectAdaptiveModel(caps);
    if (await isModelDownloaded(recommended)) {
      await setActiveModel(recommended.id);
      return recommended;
    }
    for (final spec in ModelCatalog.all) {
      if (await isModelDownloaded(spec)) {
        await setActiveModel(spec.id);
        return spec;
      }
    }
    return null;
  }

  /// Pauses an active download immediately while preserving the `.part` file & metadata.
  void pauseDownload(String modelId) {
    final handle = _activeHandles[modelId];
    handle?.abort(isPause: true);
  }

  /// Cancels an active download immediately. Preserves `.part` by default so the user
  /// can resume later unless they explicitly delete it.
  void cancelDownload(String modelId) {
    final handle = _activeHandles[modelId];
    handle?.abort(isPause: false);
  }

  /// Downloads or resumes [spec] using HTTP Range requests, redirect preservation,
  /// ETag verification, atomic installation, and strict lock cleanup.
  Future<String> downloadModel(
    LocalModelSpec spec, {
    void Function(double progress, int receivedBytes, int totalBytes)? onProgress,
    bool Function()? isCancelled,
    http.Client? client,
    bool autoActivate = true,
  }) async {
    final targetPath = await getModelFilePath(spec);
    final path = await _downloadResumable(
      modelId: spec.id,
      url: spec.downloadUrl,
      targetPath: targetPath,
      minValidBytes: 50 * 1024 * 1024,
      fallbackTotalBytes: spec.approxSizeMb * 1024 * 1024,
      onProgress: onProgress,
      isCancelled: isCancelled,
      injectedClient: client,
    );
    if (autoActivate) {
      await setActiveModel(spec.id);
    }
    return path;
  }

  Future<String> _downloadResumable({
    required String modelId,
    required String url,
    required String targetPath,
    required int minValidBytes,
    required int fallbackTotalBytes,
    void Function(double progress, int receivedBytes, int totalBytes)? onProgress,
    bool Function()? isCancelled,
    http.Client? injectedClient,
  }) async {
    if (_activeHandles.containsKey(modelId)) {
      throw StateError('التنزيل قيد التشغيل بالفعل لهذا النموذج.');
    }

    final handle = _ActiveDownloadHandle(modelId);
    _activeHandles[modelId] = handle;

    final targetFile = File(targetPath);
    final partFile = _partFileForTarget(targetPath);

    try {
      // If already installed and valid, short-circuit cleanly.
      if (await targetFile.exists() &&
          await targetFile.length() >= minValidBytes &&
          await _hasValidGgufHeader(targetFile)) {
        final len = await targetFile.length();
        onProgress?.call(1.0, len, len);
        return targetPath;
      }

      int attempt = 0;
      while (true) {
        if (handle.pauseRequested || handle.cancelRequested || (isCancelled != null && isCancelled())) {
          final bytes = await partFile.exists() ? await partFile.length() : 0;
          final prev = await readDownloadMetadata(targetPath);
          await _saveDownloadMetadata(DownloadTaskSnapshot(
            modelId: modelId,
            url: url,
            resolvedUrl: prev?.resolvedUrl,
            partPath: partFile.path,
            targetPath: targetPath,
            downloadedBytes: bytes,
            totalBytes: prev?.totalBytes ?? fallbackTotalBytes,
            etag: prev?.etag,
            lastModified: prev?.lastModified,
            state: ModelLifecycleState.paused,
            errorMessage: handle.pauseRequested ? 'تم إيقاف التنزيل مؤقتاً.' : 'تم إلغاء التنزيل (يمكنك الاستئناف لاحقاً).',
            updatedAt: DateTime.now().toUtc(),
          ));
          throw DownloadAbortedException(
            handle.pauseRequested ? 'تم إيقاف التنزيل مؤقتاً.' : 'تم إلغاء التنزيل.',
            wasPaused: handle.pauseRequested,
          );
        }

        try {
          await _performSingleResumableAttempt(
            handle: handle,
            modelId: modelId,
            url: url,
            partFile: partFile,
            targetFile: targetFile,
            minValidBytes: minValidBytes,
            fallbackTotalBytes: fallbackTotalBytes,
            onProgress: onProgress,
            isCancelled: isCancelled,
            injectedClient: injectedClient,
          );
          // Successfully verified and installed!
          return targetPath;
        } on DownloadAbortedException {
          rethrow;
        } catch (e) {
          attempt++;
          final currentBytes = await partFile.exists() ? await partFile.length() : 0;
          final prevMeta = await readDownloadMetadata(targetPath);
          final isTransient = e is SocketException ||
              e is TimeoutException ||
              e is HttpException ||
              e is http.ClientException;

          if (isTransient && attempt <= maxRetries && !handle.pauseRequested && !handle.cancelRequested) {
            final delaySec = 1 << (attempt - 1); // 1s, 2s, 4s
            await _saveDownloadMetadata(DownloadTaskSnapshot(
              modelId: modelId,
              url: url,
              resolvedUrl: prevMeta?.resolvedUrl,
              partPath: partFile.path,
              targetPath: targetPath,
              downloadedBytes: currentBytes,
              totalBytes: prevMeta?.totalBytes ?? fallbackTotalBytes,
              etag: prevMeta?.etag,
              lastModified: prevMeta?.lastModified,
              state: ModelLifecycleState.downloading,
              errorMessage: 'انقطع الاتصال — إعادة المحاولة ($attempt/$maxRetries)...',
              updatedAt: DateTime.now().toUtc(),
            ));
            await Future.any([
              Future.delayed(Duration(seconds: delaySec)),
              handle.abortedSignal.future,
            ]);
            continue;
          }

          // Non-transient or retries exhausted: preserve `.part` file for future resume!
          await _saveDownloadMetadata(DownloadTaskSnapshot(
            modelId: modelId,
            url: url,
            resolvedUrl: prevMeta?.resolvedUrl,
            partPath: partFile.path,
            targetPath: targetPath,
            downloadedBytes: currentBytes,
            totalBytes: prevMeta?.totalBytes ?? fallbackTotalBytes,
            etag: prevMeta?.etag,
            lastModified: prevMeta?.lastModified,
            state: ModelLifecycleState.failed,
            errorMessage: e.toString(),
            updatedAt: DateTime.now().toUtc(),
          ));
          rethrow;
        }
      }
    } finally {
      _activeHandles.remove(modelId);
      notifyListeners();
    }
  }

  Future<void> _performSingleResumableAttempt({
    required _ActiveDownloadHandle handle,
    required String modelId,
    required String url,
    required File partFile,
    required File targetFile,
    required int minValidBytes,
    required int fallbackTotalBytes,
    void Function(double progress, int receivedBytes, int totalBytes)? onProgress,
    bool Function()? isCancelled,
    http.Client? injectedClient,
  }) async {
    if (!await partFile.parent.exists()) {
      await partFile.parent.create(recursive: true);
    }

    int startByte = await partFile.exists() ? await partFile.length() : 0;
    final prevMeta = await readDownloadMetadata(targetFile.path);
    final httpClient = injectedClient ?? http.Client();
    handle.activeClient = httpClient;

    try {
      // Check if existing `.part` is already complete according to verified server metadata
      if (prevMeta != null &&
          (prevMeta.etag != null || prevMeta.lastModified != null) &&
          prevMeta.totalBytes > minValidBytes &&
          startByte == prevMeta.totalBytes) {
        await _verifyAndInstallPartFile(
          modelId: modelId,
          url: url,
          resolvedUrl: prevMeta.resolvedUrl,
          partFile: partFile,
          targetFile: targetFile,
          expectedTotalBytes: prevMeta.totalBytes,
          minValidBytes: minValidBytes,
          etag: prevMeta.etag,
          lastModified: prevMeta.lastModified,
          onProgress: onProgress,
        );
        return;
      }

      final headers = <String, String>{};
      if (startByte > 0) {
        headers['Range'] = 'bytes=$startByte-';
      }

      final sendResult = await _sendWithManualRedirects(
        client: httpClient,
        initialUri: Uri.parse(url),
        headers: headers,
      );
      final response = sendResult.response;
      final resolvedUrl = sendResult.finalUri.toString();
      final statusCode = response.statusCode;

      final respEtag = response.headers['etag'];
      final respLastMod = response.headers['last-modified'];
      final respContentRange = response.headers['content-range'];
      final respContentLength = response.contentLength;

      // Handle 416 Range Not Satisfiable
      if (statusCode == 416) {
        await response.stream.drain<void>();
        final rangeTotal = _parseTotalFromContentRange(respContentRange);
        if (rangeTotal != null && startByte == rangeTotal && startByte >= minValidBytes) {
          await _verifyAndInstallPartFile(
            modelId: modelId,
            url: url,
            resolvedUrl: resolvedUrl,
            partFile: partFile,
            targetFile: targetFile,
            expectedTotalBytes: rangeTotal,
            minValidBytes: minValidBytes,
            etag: respEtag ?? prevMeta?.etag,
            lastModified: respLastMod ?? prevMeta?.lastModified,
            onProgress: onProgress,
          );
          return;
        }
        // Corrupt/oversized partial file: delete and retry cleanly from 0
        if (await partFile.exists()) await partFile.delete();
        startByte = 0;
        final retryResult = await _sendWithManualRedirects(
          client: httpClient,
          initialUri: Uri.parse(url),
          headers: const {},
        );
        await _streamAndInstall(
          handle: handle,
          response: retryResult.response,
          modelId: modelId,
          url: url,
          resolvedUrl: retryResult.finalUri.toString(),
          partFile: partFile,
          targetFile: targetFile,
          startByte: 0,
          minValidBytes: minValidBytes,
          fallbackTotalBytes: fallbackTotalBytes,
          onProgress: onProgress,
          isCancelled: isCancelled,
        );
        return;
      }

      if (statusCode != 200 && statusCode != 206) {
        await response.stream.drain<void>();
        throw HttpException('فشل تنزيل النموذج (HTTP $statusCode)');
      }

      // Check version mismatch when resuming (206)
      if (statusCode == 206 && startByte > 0 && prevMeta != null) {
        final etagChanged = prevMeta.etag != null &&
            respEtag != null &&
            prevMeta.etag != respEtag;
        final lmChanged = prevMeta.lastModified != null &&
            respLastMod != null &&
            prevMeta.lastModified != respLastMod;
        final parsedRange = _parseContentRange(respContentRange);
        final rangeStartMismatch = parsedRange != null && parsedRange.start != startByte;

        if (etagChanged || lmChanged || rangeStartMismatch) {
          await response.stream.drain<void>();
          if (await partFile.exists()) await partFile.delete();
          final freshResult = await _sendWithManualRedirects(
            client: httpClient,
            initialUri: Uri.parse(url),
            headers: const {},
          );
          await _streamAndInstall(
            handle: handle,
            response: freshResult.response,
            modelId: modelId,
            url: url,
            resolvedUrl: freshResult.finalUri.toString(),
            partFile: partFile,
            targetFile: targetFile,
            startByte: 0,
            minValidBytes: minValidBytes,
            fallbackTotalBytes: fallbackTotalBytes,
            onProgress: onProgress,
            isCancelled: isCancelled,
          );
          return;
        }
      }

      // If server returned 200 OK despite Range header, NEVER append to old `.part`!
      if (statusCode == 200 && startByte > 0) {
        if (await partFile.exists()) await partFile.delete();
        startByte = 0;
      }

      await _streamAndInstall(
        handle: handle,
        response: response,
        modelId: modelId,
        url: url,
        resolvedUrl: resolvedUrl,
        partFile: partFile,
        targetFile: targetFile,
        startByte: startByte,
        minValidBytes: minValidBytes,
        fallbackTotalBytes: fallbackTotalBytes,
        onProgress: onProgress,
        isCancelled: isCancelled,
      );
    } finally {
      handle.activeSubscription = null;
      handle.activeClient = null;
      if (injectedClient == null) {
        try {
          httpClient.close();
        } catch (_) {}
      }
    }
  }

  Future<void> _streamAndInstall({
    required _ActiveDownloadHandle handle,
    required http.StreamedResponse response,
    required String modelId,
    required String url,
    required String resolvedUrl,
    required File partFile,
    required File targetFile,
    required int startByte,
    required int minValidBytes,
    required int fallbackTotalBytes,
    void Function(double progress, int receivedBytes, int totalBytes)? onProgress,
    bool Function()? isCancelled,
  }) async {
    final respEtag = response.headers['etag'];
    final respLastMod = response.headers['last-modified'];
    final parsedRange = _parseContentRange(response.headers['content-range']);
    final contentLen = response.contentLength;

    final int expectedTotalBytes;
    if (response.statusCode == 206 && parsedRange?.total != null) {
      expectedTotalBytes = parsedRange!.total!;
    } else if (response.statusCode == 206 && contentLen != null && contentLen > 0) {
      expectedTotalBytes = startByte + contentLen;
    } else if (contentLen != null && contentLen > 0) {
      expectedTotalBytes = contentLen;
    } else {
      expectedTotalBytes = fallbackTotalBytes;
    }

    int receivedBytes = startByte;
    final sink = partFile.openWrite(
      mode: startByte > 0 ? FileMode.append : FileMode.write,
    );

    await _saveDownloadMetadata(DownloadTaskSnapshot(
      modelId: modelId,
      url: url,
      resolvedUrl: resolvedUrl,
      partPath: partFile.path,
      targetPath: targetFile.path,
      downloadedBytes: receivedBytes,
      totalBytes: expectedTotalBytes,
      etag: respEtag,
      lastModified: respLastMod,
      state: ModelLifecycleState.downloading,
      errorMessage: null,
      updatedAt: DateTime.now().toUtc(),
    ));
    onProgress?.call(
      expectedTotalBytes > 0 ? (receivedBytes / expectedTotalBytes).clamp(0.0, 0.999) : 0.0,
      receivedBytes,
      expectedTotalBytes,
    );

    final streamDone = Completer<void>();
    int lastSavedMetaBytes = receivedBytes;

    final sub = response.stream.timeout(chunkTimeout).listen(
      (chunk) {
        if (handle.pauseRequested || handle.cancelRequested || (isCancelled != null && isCancelled())) {
          if (!streamDone.isCompleted) {
            streamDone.completeError(
              DownloadAbortedException(
                handle.pauseRequested ? 'تم إيقاف التنزيل مؤقتاً.' : 'تم إلغاء التنزيل.',
                wasPaused: handle.pauseRequested,
              ),
            );
          }
          return;
        }
        sink.add(chunk);
        receivedBytes += chunk.length;
        // Cap displayed progress at 0.999 until file verification & atomic install succeed.
        final progress = expectedTotalBytes > 0
            ? (receivedBytes / expectedTotalBytes).clamp(0.0, 0.999)
            : 0.0;
        _liveSnapshots[modelId] = DownloadTaskSnapshot(
          modelId: modelId,
          url: url,
          resolvedUrl: resolvedUrl,
          partPath: partFile.path,
          targetPath: targetFile.path,
          downloadedBytes: receivedBytes,
          totalBytes: expectedTotalBytes,
          etag: respEtag,
          lastModified: respLastMod,
          state: ModelLifecycleState.downloading,
          updatedAt: DateTime.now().toUtc(),
        );
        onProgress?.call(progress, receivedBytes, expectedTotalBytes);

        // Persist metadata periodically every ~512 KB so progress survives sudden kill
        if (receivedBytes - lastSavedMetaBytes >= 512 * 1024) {
          lastSavedMetaBytes = receivedBytes;
          unawaited(_saveDownloadMetadata(_liveSnapshots[modelId]!));
        }
      },
      onError: (Object err, StackTrace st) {
        if (!streamDone.isCompleted) {
          if (handle.pauseRequested || handle.cancelRequested || (isCancelled != null && isCancelled())) {
            streamDone.completeError(
              DownloadAbortedException(
                handle.pauseRequested ? 'تم إيقاف التنزيل مؤقتاً.' : 'تم إلغاء التنزيل.',
                wasPaused: handle.pauseRequested,
              ),
            );
          } else {
            streamDone.completeError(err, st);
          }
        }
      },
      onDone: () {
        if (!streamDone.isCompleted) streamDone.complete();
      },
      cancelOnError: true,
    );
    handle.activeSubscription = sub;

    // Also race against external abort signal so Pause/Cancel wakes up immediately even on a stalled socket!
    try {
      await Future.any([
        streamDone.future,
        handle.abortedSignal.future.then((_) {
          throw DownloadAbortedException(
            handle.pauseRequested ? 'تم إيقاف التنزيل مؤقتاً.' : 'تم إلغاء التنزيل.',
            wasPaused: handle.pauseRequested,
          );
        }),
      ]);
    } catch (e) {
      await sub.cancel();
      await sink.flush();
      await sink.close();
      final actualBytes = await partFile.exists() ? await partFile.length() : receivedBytes;
      if (e is DownloadAbortedException) {
        await _saveDownloadMetadata(DownloadTaskSnapshot(
          modelId: modelId,
          url: url,
          resolvedUrl: resolvedUrl,
          partPath: partFile.path,
          targetPath: targetFile.path,
          downloadedBytes: actualBytes,
          totalBytes: expectedTotalBytes,
          etag: respEtag,
          lastModified: respLastMod,
          state: ModelLifecycleState.paused,
          errorMessage: e.wasPaused ? 'تم إيقاف التنزيل مؤقتاً.' : 'تم إلغاء التنزيل (محفوظ للاستئناف).',
          updatedAt: DateTime.now().toUtc(),
        ));
      }
      rethrow;
    }

    await sink.flush();
    await sink.close();

    final exactHeaderTotal = (response.statusCode == 206 && parsedRange?.total != null)
        ? parsedRange!.total
        : (contentLen != null && contentLen > 0
            ? (response.statusCode == 206 ? startByte + contentLen : contentLen)
            : null);

    await _verifyAndInstallPartFile(
      modelId: modelId,
      url: url,
      resolvedUrl: resolvedUrl,
      partFile: partFile,
      targetFile: targetFile,
      expectedTotalBytes: exactHeaderTotal,
      minValidBytes: minValidBytes,
      etag: respEtag,
      lastModified: respLastMod,
      onProgress: onProgress,
    );
  }

  Future<void> _verifyAndInstallPartFile({
    required String modelId,
    required String url,
    String? resolvedUrl,
    required File partFile,
    required File targetFile,
    required int? expectedTotalBytes,
    required int minValidBytes,
    String? etag,
    String? lastModified,
    void Function(double progress, int receivedBytes, int totalBytes)? onProgress,
  }) async {
    if (!await partFile.exists()) {
      throw Exception('ملف التنزيل المؤقت غير موجود للتحقق.');
    }

    final actualBytes = await partFile.length();

    // 1. Downloaded state -> verify exact expected size & minimum size
    if (expectedTotalBytes != null && actualBytes != expectedTotalBytes) {
      throw HttpException(
        'حجم الملف غير مكتمل ($actualBytes / $expectedTotalBytes بايت). يمكنك استئناف التنزيل.',
      );
    }
    if (actualBytes < minValidBytes) {
      await partFile.delete();
      throw Exception('حجم الملف أصغر من الحد الأدنى الصالح ($actualBytes بايت).');
    }

    // 2. Verify GGUF magic header
    if (!await _hasValidGgufHeader(partFile)) {
      await partFile.delete();
      throw Exception('الملف الذي تم تنزيله ليس بصيغة GGUF صالحة.');
    }

    await _saveDownloadMetadata(DownloadTaskSnapshot(
      modelId: modelId,
      url: url,
      resolvedUrl: resolvedUrl,
      partPath: partFile.path,
      targetPath: targetFile.path,
      downloadedBytes: actualBytes,
      totalBytes: actualBytes,
      etag: etag,
      lastModified: lastModified,
      state: ModelLifecycleState.verified,
      updatedAt: DateTime.now().toUtc(),
    ));

    // 3. Atomic move/copy to final installed path
    if (await targetFile.exists()) {
      await targetFile.delete();
    }
    try {
      await partFile.rename(targetFile.path);
    } catch (_) {
      await partFile.copy(targetFile.path);
      await partFile.delete();
    }

    if (!await targetFile.exists() || await targetFile.length() != actualBytes) {
      throw Exception('فشل نقل النموذج إلى مسار التثبيت النهائي.');
    }

    await _saveDownloadMetadata(DownloadTaskSnapshot(
      modelId: modelId,
      url: url,
      resolvedUrl: resolvedUrl,
      partPath: partFile.path,
      targetPath: targetFile.path,
      downloadedBytes: actualBytes,
      totalBytes: actualBytes,
      etag: etag,
      lastModified: lastModified,
      state: ModelLifecycleState.installed,
      errorMessage: null,
      updatedAt: DateTime.now().toUtc(),
    ));
    onProgress?.call(1.0, actualBytes, actualBytes);
  }

  /// Sends GET manually across redirects (up to 6 hops) so Range headers
  /// are reliably preserved across CDN redirects (e.g., huggingface.co -> cdn.hf.co).
  Future<({http.StreamedResponse response, Uri finalUri})> _sendWithManualRedirects({
    required http.Client client,
    required Uri initialUri,
    required Map<String, String> headers,
    int maxRedirects = 6,
  }) async {
    var currentUri = initialUri;
    for (int hop = 0; hop <= maxRedirects; hop++) {
      final request = http.Request('GET', currentUri)
        ..followRedirects = false
        ..headers.addAll(headers);
      final response = await client.send(request).timeout(const Duration(seconds: 30));
      if (response.statusCode == 301 ||
          response.statusCode == 302 ||
          response.statusCode == 303 ||
          response.statusCode == 307 ||
          response.statusCode == 308) {
        final location = response.headers['location'];
        await response.stream.drain<void>();
        if (location == null || location.isEmpty) {
          throw HttpException('إعادة توجيه بدون عنوان هدف (HTTP ${response.statusCode})');
        }
        currentUri = currentUri.resolve(location);
        continue;
      }
      return (response: response, finalUri: currentUri);
    }
    throw const HttpException('تجاوز عدد مرات إعادة التوجيه المسموح به.');
  }

  ({int start, int end, int? total})? _parseContentRange(String? header) {
    if (header == null || header.isEmpty) return null;
    final m = RegExp(r'bytes\s+(\d+)-(\d+)/(\d+|\*)', caseSensitive: false).firstMatch(header);
    if (m == null) return null;
    final start = int.tryParse(m.group(1) ?? '');
    final end = int.tryParse(m.group(2) ?? '');
    final total = m.group(3) == '*' ? null : int.tryParse(m.group(3) ?? '');
    if (start == null || end == null) return null;
    return (start: start, end: end, total: total);
  }

  int? _parseTotalFromContentRange(String? header) {
    if (header == null || header.isEmpty) return null;
    final m = RegExp(r'bytes\s+(?:\d+-\d+|\*)/(\d+)', caseSensitive: false).firstMatch(header);
    return m != null ? int.tryParse(m.group(1) ?? '') : null;
  }

  /// Computes SHA-256 checksum for an installed GGUF file.
  Future<String> computeChecksum(LocalModelSpec spec) async {
    final file = File(await getModelFilePath(spec));
    if (!await file.exists()) {
      throw Exception('ملف النموذج غير موجود.');
    }
    final digest = await sha256.bind(file.openRead()).first;
    return digest.toString();
  }

  Future<void> deleteModel(String modelId) async {
    if (_activeHandles.containsKey(modelId)) {
      cancelDownload(modelId);
    }
    final spec = ModelCatalog.findById(modelId);
    if (spec == null) return;
    final targetPath = await getModelFilePath(spec);
    final file = File(targetPath);
    if (await file.exists()) {
      await file.delete();
    }
    final partFile = _partFileForTarget(targetPath);
    if (await partFile.exists()) {
      await partFile.delete();
    }
    await _deleteDownloadMetadata(targetPath, modelId);

    final cfg = await _readConfig();
    if (cfg['active_model_id'] == modelId) {
      cfg.remove('active_model_id');
      await _writeConfig(cfg);
    }
    notifyListeners();
  }

  // ============================================================
  // Independent Neural Embedding Model Management (E5-small)
  // ============================================================

  Future<String> getEmbeddingModelFilePath(EmbeddingModelSpec spec) async {
    final dir = await _getModelsDir();
    final embDir = Directory(p.join(dir.path, 'embeddings'));
    if (!await embDir.exists()) {
      await embDir.create(recursive: true);
    }
    return p.join(embDir.path, spec.fileName);
  }

  Future<bool> isEmbeddingModelDownloaded(EmbeddingModelSpec spec) async {
    final file = File(await getEmbeddingModelFilePath(spec));
    if (!await file.exists()) return false;
    final len = await file.length();
    if (len <= 20 * 1024 * 1024) return false;
    return await _hasValidGgufHeader(file);
  }

  Future<DownloadTaskSnapshot?> getEmbeddingDownloadSnapshot(EmbeddingModelSpec spec) async {
    final targetPath = await getEmbeddingModelFilePath(spec);
    return getReconciledSnapshot(
      modelId: spec.id,
      url: spec.downloadUrl,
      targetPath: targetPath,
      fallbackTotalBytes: spec.approxSizeMb * 1024 * 1024,
    );
  }

  Future<String> downloadEmbeddingModel(
    EmbeddingModelSpec spec, {
    void Function(double progress, int receivedBytes, int totalBytes)? onProgress,
    bool Function()? isCancelled,
    http.Client? client,
  }) async {
    final targetPath = await getEmbeddingModelFilePath(spec);
    return _downloadResumable(
      modelId: spec.id,
      url: spec.downloadUrl,
      targetPath: targetPath,
      minValidBytes: 20 * 1024 * 1024,
      fallbackTotalBytes: spec.approxSizeMb * 1024 * 1024,
      onProgress: onProgress,
      isCancelled: isCancelled,
      injectedClient: client,
    );
  }

  Future<void> deleteEmbeddingModel(EmbeddingModelSpec spec) async {
    if (_activeHandles.containsKey(spec.id)) {
      cancelDownload(spec.id);
    }
    final targetPath = await getEmbeddingModelFilePath(spec);
    final file = File(targetPath);
    if (await file.exists()) {
      await file.delete();
    }
    final partFile = _partFileForTarget(targetPath);
    if (await partFile.exists()) {
      await partFile.delete();
    }
    await _deleteDownloadMetadata(targetPath, spec.id);
    notifyListeners();
  }
}
