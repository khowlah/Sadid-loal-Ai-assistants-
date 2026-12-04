import 'dart:async';
import 'package:flutter/material.dart';
import '../../ai/llm/local_llm_service.dart';
import '../../ai/llm/model_catalog.dart';
import '../../ai/llm/model_manager_service.dart';
import '../shared/localization/app_strings.dart';
import '../shared/theme/sadeed_theme.dart';
import '../shared/widgets/sadeed_ui_components.dart';

/// Independent UI sheet for downloading, pausing, resuming, verifying,
/// activating, loading, and deleting on-device GGUF models.
class ModelManagerSheet extends StatefulWidget {
  final LocalLLMService llmService;
  final VoidCallback onStatusChanged;

  const ModelManagerSheet({
    super.key,
    required this.llmService,
    required this.onStatusChanged,
  });

  @override
  State<ModelManagerSheet> createState() => _ModelManagerSheetState();
}

class _ModelManagerSheetState extends State<ModelManagerSheet> {
  DeviceCapabilityProfile? _caps;
  LocalModelSpec? _recommended;
  List<ModelStorageStatus> _statuses = [];
  bool _e5Downloaded = false;
  DownloadTaskSnapshot? _e5Snapshot;
  bool _isBusy = false;
  String? _statusMessage;

  final Map<String, ({int received, int total})> _liveProgress = {};
  DateTime _lastUiTick = DateTime.fromMillisecondsSinceEpoch(0);

  ModelManagerService get _mm => widget.llmService.modelManager;

  @override
  void initState() {
    super.initState();
    _mm.addListener(_onManagerChanged);
    _loadState();
  }

  @override
  void dispose() {
    _mm.removeListener(_onManagerChanged);
    super.dispose();
  }

  void _onManagerChanged() {
    if (!mounted) return;
    _loadState();
  }

  Future<void> _loadState() async {
    final caps = _caps ?? await ModelCatalog.detectCapabilities();
    final rec = _recommended ?? ModelCatalog.selectAdaptiveModel(caps);
    final loadedId =
        widget.llmService.isModelLoaded ? widget.llmService.activeSpec?.id : null;
    final statuses = await _mm.listModelStatuses(loadedModelId: loadedId);
    final e5Ok = await _mm.isEmbeddingModelDownloaded(ModelCatalog.e5SmallQ8);
    final e5Snap = await _mm.getEmbeddingDownloadSnapshot(ModelCatalog.e5SmallQ8);

    if (mounted) {
      setState(() {
        _caps = caps;
        _recommended = rec;
        _statuses = statuses;
        _e5Downloaded = e5Ok;
        _e5Snapshot = e5Snap;
      });
    }
  }

  String _formatMb(int bytes) => (bytes / (1024 * 1024)).toStringAsFixed(1);

  String _stateLabel(ModelLifecycleState state) {
    switch (state) {
      case ModelLifecycleState.notDownloaded:
        return 'غير مُنزّل';
      case ModelLifecycleState.downloading:
        return 'جارٍ التنزيل...';
      case ModelLifecycleState.paused:
        return 'متوقف مؤقتاً (قابل للاستئناف)';
      case ModelLifecycleState.downloaded:
        return 'مكتمل — جارٍ التحقق';
      case ModelLifecycleState.verified:
        return 'تم التحقق — جارٍ التثبيت';
      case ModelLifecycleState.installed:
        return 'مُثبّت وجاهز';
      case ModelLifecycleState.loaded:
        return 'مُحمّل في الذاكرة';
      case ModelLifecycleState.active:
        return 'مُفعّل ✓';
      case ModelLifecycleState.failed:
        return 'فشل / متوقف — اضغط للمحاولة';
    }
  }

  void _handleProgress(String id, int received, int total) {
    _liveProgress[id] = (received: received, total: total);
    final now = DateTime.now();
    if (now.difference(_lastUiTick).inMilliseconds >= 150) {
      _lastUiTick = now;
      if (mounted) setState(() {});
    }
  }

  Future<void> _startOrResumeModel(LocalModelSpec spec) async {
    setState(() {
      _statusMessage = 'جارٍ تنزيل/استئناف ${spec.displayName}...';
    });

    try {
      await _mm.downloadModel(
        spec,
        onProgress: (progress, received, total) =>
            _handleProgress(spec.id, received, total),
      );
      _liveProgress.remove(spec.id);
      if (mounted) {
        setState(() {
          _statusMessage =
              'تم التحقق من ${spec.displayName} وتثبيته وتفعيله بنجاح (يعمل الآن أوفلاين).';
        });
      }
      await _loadState();
      widget.onStatusChanged();
    } on DownloadAbortedException catch (e) {
      _liveProgress.remove(spec.id);
      if (mounted) {
        setState(() {
          _statusMessage = e.message;
        });
      }
      await _loadState();
    } catch (e) {
      _liveProgress.remove(spec.id);
      if (mounted) {
        setState(() {
          _statusMessage = 'تعذر إكمال تنزيل ${spec.shortLabel}: $e';
        });
      }
      await _loadState();
    }
  }

  Future<void> _startOrResumeE5() async {
    const spec = ModelCatalog.e5SmallQ8;
    setState(() {
      _statusMessage = 'جارٍ تنزيل/استئناف ${spec.displayName}...';
    });
    try {
      await _mm.downloadEmbeddingModel(
        spec,
        onProgress: (progress, received, total) =>
            _handleProgress(spec.id, received, total),
      );
      _liveProgress.remove(spec.id);
      if (mounted) {
        setState(() {
          _statusMessage =
              'تم التحقق من محرك التضمين E5 وتثبيته بنجاح (يعمل أوفلاين).';
        });
      }
      await _loadState();
    } on DownloadAbortedException catch (e) {
      _liveProgress.remove(spec.id);
      if (mounted) {
        setState(() {
          _statusMessage = e.message;
        });
      }
      await _loadState();
    } catch (e) {
      _liveProgress.remove(spec.id);
      if (mounted) {
        setState(() {
          _statusMessage = 'تعذر تنزيل E5: $e';
        });
      }
      await _loadState();
    }
  }

  Future<bool> _confirmDelete(String title, {required bool isPartial}) async {
    final res = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(isPartial ? 'حذف التنزيل الجزئي' : 'حذف النموذج المثبت'),
        content: Text(
          isPartial
              ? 'هل تريد حذف الملف الجزئي المحفوظ لـ "$title" نهائياً؟ ستفقد التقدم الحالي وتبدأ من الصفر لاحقاً.'
              : 'هل تريد حذف "$title" نهائياً من الجهاز؟',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('تراجع'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: SadeedColors.errorCrimson,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('حذف نهائي'),
          ),
        ],
      ),
    );
    return res == true;
  }

  Future<void> _deleteModelConfirmed(
    LocalModelSpec spec, {
    required bool isPartial,
  }) async {
    if (!await _confirmDelete(spec.displayName, isPartial: isPartial)) return;
    setState(() => _isBusy = true);
    try {
      if (widget.llmService.activeSpec?.id == spec.id) {
        await widget.llmService.releaseResources();
      }
      await _mm.deleteModel(spec.id);
      _liveProgress.remove(spec.id);
      if (mounted) {
        setState(() {
          _isBusy = false;
          _statusMessage = isPartial
              ? 'تم حذف الملف الجزئي لـ ${spec.shortLabel}.'
              : 'تم حذف ${spec.displayName} وتحرير المساحة.';
        });
      }
      await _loadState();
      widget.onStatusChanged();
    } catch (e) {
      if (mounted) {
        setState(() {
          _isBusy = false;
          _statusMessage = 'تعذر الحذف: $e';
        });
      }
    }
  }

  Future<void> _deleteE5Confirmed({required bool isPartial}) async {
    if (!await _confirmDelete(
      ModelCatalog.e5SmallQ8.displayName,
      isPartial: isPartial,
    )) {
      return;
    }
    setState(() => _isBusy = true);
    try {
      await _mm.deleteEmbeddingModel(ModelCatalog.e5SmallQ8);
      _liveProgress.remove(ModelCatalog.e5SmallQ8.id);
      if (mounted) {
        setState(() {
          _isBusy = false;
          _statusMessage =
              'تم حذف محرك E5 (سيعود البحث للوضع اللفظي + BM25).';
        });
      }
      await _loadState();
    } catch (e) {
      if (mounted) {
        setState(() {
          _isBusy = false;
          _statusMessage = 'تعذر الحذف: $e';
        });
      }
    }
  }

  Future<void> _activateAndLoad(LocalModelSpec spec) async {
    setState(() {
      _isBusy = true;
      _statusMessage = 'جارٍ تحميل ${spec.displayName} في الذاكرة...';
    });
    try {
      await _mm.setActiveModel(spec.id);
      await widget.llmService.ensureModelLoaded(overrideSpec: spec);
      if (mounted) {
        setState(() {
          _isBusy = false;
          _statusMessage = 'تم تحميل وتفعيل ${spec.displayName} بنجاح.';
        });
      }
      await _loadState();
      widget.onStatusChanged();
    } catch (e) {
      if (mounted) {
        setState(() {
          _isBusy = false;
          _statusMessage = 'خطأ أثناء التحميل: $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = SadeedStrings.of(context);
    final anyDownloading = _mm.activeDownloadModelId != null;

    return SafeArea(
      child: ConstrainedBox(
        constraints:
            BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.86),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: SadeedColors.hairlineBorder,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: SadeedColors.softSage,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: SadeedColors.sageBorder),
                    ),
                    child: const Icon(
                      Icons.memory_rounded,
                      color: SadeedColors.deepForestGreen,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      s.t(
                        'إدارة النماذج المحلية (On-Device GGUF)',
                        'Local AI Models (On-Device GGUF)',
                      ),
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: SadeedColors.charcoal,
                      ),
                    ),
                  ),
                  if (widget.llmService.isModelLoaded)
                    TextButton(
                      onPressed: _isBusy
                          ? null
                          : () async {
                              await widget.llmService.releaseResources();
                              await _loadState();
                              widget.onStatusChanged();
                            },
                      child: Text(s.t('تفريغ الذاكرة', 'Unload')),
                    ),
                ],
              ),
              if (_caps != null && _recommended != null) ...[
                const SizedBox(height: 12),
                SadeedBanner.info(
                  icon: Icons.devices_rounded,
                  message:
                      '${s.t("مواصفات الجهاز", "Device specs")}: ${_caps!.totalRamGb.toStringAsFixed(1)} GB RAM • ${_caps!.cpuCores} ${s.t("أنوية", "cores")}\n'
                      '${s.t("الخيار الموصى به تلقائياً", "Recommended")}: ${_recommended!.displayName}',
                ),
              ],
              if (_statusMessage != null) ...[
                const SizedBox(height: 10),
                SadeedBanner(
                  icon: Icons.info_outline_rounded,
                  message: _statusMessage!,
                  backgroundColor: SadeedColors.champagneGoldTint,
                  foregroundColor: SadeedColors.champagneGoldDark,
                  borderColor: SadeedColors.goldBorder,
                ),
              ],
              const SizedBox(height: 14),
              ..._statuses.map((st) {
                final spec = st.spec;
                final isDownloadingThis = _mm.isDownloadingModel(spec.id);
                final isRecommended = _recommended?.id == spec.id;
                final snap = _mm.getLiveSnapshot(spec.id) ?? st.downloadSnapshot;
                final live = _liveProgress[spec.id];
                final received = live?.received ?? snap?.downloadedBytes ?? 0;
                final total = live?.total ??
                    ((snap != null && snap.totalBytes > 0)
                        ? snap.totalBytes
                        : spec.approxSizeMb * 1024 * 1024);
                final progress =
                    total > 0 ? (received / total).clamp(0.0, 1.0) : 0.0;
                final effectiveState = isDownloadingThis
                    ? ModelLifecycleState.downloading
                    : st.lifecycleState;

                return Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: SadeedColors.purePaper,
                    borderRadius: BorderRadius.circular(SadeedRadii.lg),
                    border: Border.all(
                      color: st.isActive
                          ? SadeedColors.deepForestGreen
                          : SadeedColors.hairlineBorder,
                      width: st.isActive ? 1.4 : 1,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              spec.displayName,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 13.5,
                                color: SadeedColors.charcoal,
                              ),
                            ),
                          ),
                          if (isRecommended)
                            SadeedStatusPill.gold(
                              label: s.t('موصى به', 'Recommended'),
                            ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '${spec.description}\nالحجم: ${spec.approxSizeMb} MB • الذاكرة المطلوبة: ${spec.minRamGb.toStringAsFixed(1)} GB • الحالة: ${_stateLabel(effectiveState)}',
                        style: const TextStyle(
                          fontSize: 11.5,
                          height: 1.5,
                          color: SadeedColors.charcoalSecondary,
                        ),
                      ),
                      if (isDownloadingThis ||
                          effectiveState == ModelLifecycleState.paused ||
                          (effectiveState == ModelLifecycleState.failed &&
                              received > 0)) ...[
                        const SizedBox(height: 10),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: progress,
                            minHeight: 5,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              '${(progress * 100).toStringAsFixed(1)}% (${_formatMb(received)} / ${_formatMb(total)} MB)',
                              style: const TextStyle(
                                fontSize: 11.5,
                                color: SadeedColors.charcoalSecondary,
                              ),
                            ),
                            if (isDownloadingThis)
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  TextButton(
                                    onPressed: () => _mm.pauseDownload(spec.id),
                                    child: const Text('إيقاف مؤقت'),
                                  ),
                                  TextButton(
                                    onPressed: () => _mm.cancelDownload(spec.id),
                                    child: const Text(
                                      'إلغاء',
                                      style: TextStyle(
                                        color: SadeedColors.errorCrimson,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                          ],
                        ),
                      ],
                      if (!isDownloadingThis) ...[
                        const SizedBox(height: 10),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            if (st.isDownloaded) ...[
                              TextButton.icon(
                                onPressed: _isBusy
                                    ? null
                                    : () => _deleteModelConfirmed(
                                          spec,
                                          isPartial: false,
                                        ),
                                icon: const Icon(
                                  Icons.delete_outline_rounded,
                                  size: 16,
                                  color: SadeedColors.errorCrimson,
                                ),
                                label: const Text(
                                  'حذف',
                                  style: TextStyle(
                                    color: SadeedColors.errorCrimson,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              FilledButton(
                                onPressed: _isBusy
                                    ? null
                                    : () => _activateAndLoad(spec),
                                child: Text(
                                  st.isActive
                                      ? (st.isLoaded
                                          ? 'مُفعّل ومُحمّل ✓'
                                          : 'مُفعّل ✓')
                                      : 'تفعيل وتحميل',
                                ),
                              ),
                            ] else if (effectiveState ==
                                    ModelLifecycleState.paused ||
                                effectiveState ==
                                    ModelLifecycleState.failed) ...[
                              if (received > 0)
                                TextButton.icon(
                                  onPressed: _isBusy
                                      ? null
                                      : () => _deleteModelConfirmed(
                                            spec,
                                            isPartial: true,
                                          ),
                                  icon: const Icon(
                                    Icons.delete_outline_rounded,
                                    size: 16,
                                    color: SadeedColors.errorCrimson,
                                  ),
                                  label: const Text(
                                    'حذف الجزئي',
                                    style: TextStyle(
                                      color: SadeedColors.errorCrimson,
                                    ),
                                  ),
                                ),
                              const SizedBox(width: 8),
                              FilledButton.icon(
                                onPressed: (anyDownloading || _isBusy)
                                    ? null
                                    : () => _startOrResumeModel(spec),
                                icon: Icon(
                                  effectiveState == ModelLifecycleState.failed
                                      ? Icons.refresh_rounded
                                      : Icons.play_arrow_rounded,
                                  size: 16,
                                ),
                                label: Text(
                                  effectiveState == ModelLifecycleState.failed
                                      ? 'إعادة المحاولة'
                                      : 'استئناف التنزيل',
                                ),
                              ),
                            ] else ...[
                              FilledButton.icon(
                                onPressed: (anyDownloading || _isBusy)
                                    ? null
                                    : () => _startOrResumeModel(spec),
                                icon: const Icon(Icons.download_rounded, size: 16),
                                label: const Text('تنزيل أوفلاين'),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ],
                  ),
                );
              }),
              const SizedBox(height: 10),
              const Divider(height: 1),
              const SizedBox(height: 14),
              Row(
                children: [
                  const Icon(
                    Icons.hub_outlined,
                    size: 18,
                    color: SadeedColors.deepForestGreen,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    s.t(
                      'محرك الفهم الدلالي للمستندات (مستقل)',
                      'Semantic Document Embedding Engine',
                    ),
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: SadeedColors.charcoal,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              _buildE5Card(anyDownloading),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildE5Card(bool anyDownloading) {
    const spec = ModelCatalog.e5SmallQ8;
    final isDownloading = _mm.isDownloadingModel(spec.id);
    final snap = _mm.getLiveSnapshot(spec.id) ?? _e5Snapshot;
    final live = _liveProgress[spec.id];
    final received = live?.received ?? snap?.downloadedBytes ?? 0;
    final total = live?.total ??
        ((snap != null && snap.totalBytes > 0)
            ? snap.totalBytes
            : spec.approxSizeMb * 1024 * 1024);
    final progress = total > 0 ? (received / total).clamp(0.0, 1.0) : 0.0;
    final state = _e5Downloaded
        ? ModelLifecycleState.installed
        : (isDownloading
            ? ModelLifecycleState.downloading
            : (snap?.state == ModelLifecycleState.failed
                ? ModelLifecycleState.failed
                : (received > 0
                    ? ModelLifecycleState.paused
                    : ModelLifecycleState.notDownloaded)));

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: SadeedColors.purePaper,
        borderRadius: BorderRadius.circular(SadeedRadii.lg),
        border: Border.all(color: SadeedColors.hairlineBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            spec.displayName,
            style: const TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 13.5,
              color: SadeedColors.charcoal,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '${spec.description}\nالحجم: ${spec.approxSizeMb} MB • الترخيص: ${spec.license} • الحالة: ${_stateLabel(state)}',
            style: const TextStyle(
              fontSize: 11.5,
              height: 1.5,
              color: SadeedColors.charcoalSecondary,
            ),
          ),
          if (isDownloading ||
              state == ModelLifecycleState.paused ||
              (state == ModelLifecycleState.failed && received > 0)) ...[
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(value: progress, minHeight: 5),
            ),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  '${(progress * 100).toStringAsFixed(1)}% (${_formatMb(received)} / ${_formatMb(total)} MB)',
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: SadeedColors.charcoalSecondary,
                  ),
                ),
                if (isDownloading)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextButton(
                        onPressed: () => _mm.pauseDownload(spec.id),
                        child: const Text('إيقاف مؤقت'),
                      ),
                      TextButton(
                        onPressed: () => _mm.cancelDownload(spec.id),
                        child: const Text(
                          'إلغاء',
                          style: TextStyle(color: SadeedColors.errorCrimson),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ],
          if (!isDownloading) ...[
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (_e5Downloaded) ...[
                  TextButton.icon(
                    onPressed: _isBusy
                        ? null
                        : () => _deleteE5Confirmed(isPartial: false),
                    icon: const Icon(
                      Icons.delete_outline_rounded,
                      size: 16,
                      color: SadeedColors.errorCrimson,
                    ),
                    label: const Text(
                      'حذف',
                      style: TextStyle(color: SadeedColors.errorCrimson),
                    ),
                  ),
                  const SizedBox(width: 8),
                  SadeedStatusPill.success(label: 'مُثبّت ومُفعّل ✓'),
                ] else if (state == ModelLifecycleState.paused ||
                    state == ModelLifecycleState.failed) ...[
                  if (received > 0)
                    TextButton.icon(
                      onPressed: _isBusy
                          ? null
                          : () => _deleteE5Confirmed(isPartial: true),
                      icon: const Icon(
                        Icons.delete_outline_rounded,
                        size: 16,
                        color: SadeedColors.errorCrimson,
                      ),
                      label: const Text(
                        'حذف الجزئي',
                        style: TextStyle(color: SadeedColors.errorCrimson),
                      ),
                    ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    onPressed:
                        (anyDownloading || _isBusy) ? null : _startOrResumeE5,
                    icon: Icon(
                      state == ModelLifecycleState.failed
                          ? Icons.refresh_rounded
                          : Icons.play_arrow_rounded,
                      size: 16,
                    ),
                    label: Text(
                      state == ModelLifecycleState.failed
                          ? 'إعادة المحاولة'
                          : 'استئناف التنزيل',
                    ),
                  ),
                ] else
                  FilledButton.icon(
                    onPressed:
                        (anyDownloading || _isBusy) ? null : _startOrResumeE5,
                    icon: const Icon(Icons.download_rounded, size: 16),
                    label: const Text('تنزيل E5 أوفلاين'),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
