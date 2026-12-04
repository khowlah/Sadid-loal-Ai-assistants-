import 'dart:io';
import 'dart:math';

class LocalModelSpec {
  final String id;
  final String family;
  final String shortLabel;
  final String displayName;
  final String description;
  final String fileName;
  final String downloadUrl;
  final int approxSizeMb;
  final double minRamGb;
  final int contextTokens;
  final int defaultMaxNewTokens;
  final bool supportsSystemRole;

  const LocalModelSpec({
    required this.id,
    required this.family,
    required this.shortLabel,
    required this.displayName,
    required this.description,
    required this.fileName,
    required this.downloadUrl,
    required this.approxSizeMb,
    required this.minRamGb,
    this.contextTokens = 2048,
    this.defaultMaxNewTokens = 240,
    this.supportsSystemRole = true,
  });
}

class EmbeddingModelSpec {
  final String id;
  final String displayName;
  final String description;
  final String fileName;
  final String downloadUrl;
  final int approxSizeMb;
  final double minRamGb;
  final int contextTokens;
  final int dimension;
  final String license;

  const EmbeddingModelSpec({
    required this.id,
    required this.displayName,
    required this.description,
    required this.fileName,
    required this.downloadUrl,
    required this.approxSizeMb,
    required this.minRamGb,
    this.contextTokens = 512,
    this.dimension = 384,
    this.license = 'MIT',
  });
}

class DeviceCapabilityProfile {
  final int totalRamMb;
  final int cpuCores;
  final int recommendedThreads;
  final String platformName;

  const DeviceCapabilityProfile({
    required this.totalRamMb,
    required this.cpuCores,
    required this.recommendedThreads,
    required this.platformName,
  });

  double get totalRamGb => totalRamMb / 1024.0;
}

class ModelCatalog {
  static const LocalModelSpec qwen05B = LocalModelSpec(
    id: 'qwen2_5_0_5b_q4',
    family: 'Qwen 2.5',
    shortLabel: 'Qwen 0.5B',
    displayName: 'Qwen 2.5 (0.5B) — خفيف وسريع',
    description: 'خيار سريع ومنخفض استهلاك الذاكرة للأجهزة المتوسطة (4 جيجابايت رام فأعلى).',
    fileName: 'qwen2.5-0.5b-instruct-q4_k_m.gguf',
    downloadUrl:
        'https://huggingface.co/Qwen/Qwen2.5-0.5B-Instruct-GGUF/resolve/main/qwen2.5-0.5b-instruct-q4_k_m.gguf',
    approxSizeMb: 469,
    minRamGb: 3.5,
    contextTokens: 2048,
    defaultMaxNewTokens: 280,
  );

  static const LocalModelSpec llama32_1B = LocalModelSpec(
    id: 'llama_3_2_1b_q4',
    family: 'Llama 3.2',
    shortLabel: 'Llama 3.2 1B',
    displayName: 'Llama 3.2 (1B) — متوازن',
    description: 'نموذج Meta خفيف ومتوازن للحوار العام والإنجليزية والعربية الأساسية (4.5+ جيجابايت رام).',
    fileName: 'Llama-3.2-1B-Instruct-Q4_K_M.gguf',
    downloadUrl:
        'https://huggingface.co/bartowski/Llama-3.2-1B-Instruct-GGUF/resolve/main/Llama-3.2-1B-Instruct-Q4_K_M.gguf',
    approxSizeMb: 770,
    minRamGb: 4.5,
    contextTokens: 4096,
    defaultMaxNewTokens: 384,
  );

  static const LocalModelSpec qwen15B = LocalModelSpec(
    id: 'qwen2_5_1_5b_q4',
    family: 'Qwen 2.5',
    shortLabel: 'Qwen 1.5B',
    displayName: 'Qwen 2.5 (1.5B) — عربي متقن',
    description: 'فهم أعمق للعربية والاستنتاج المنطقي، مناسب للأجهزة بذاكرة 6 جيجابايت رام فأعلى.',
    fileName: 'qwen2.5-1.5b-instruct-q4_k_m.gguf',
    downloadUrl:
        'https://huggingface.co/Qwen/Qwen2.5-1.5B-Instruct-GGUF/resolve/main/qwen2.5-1.5b-instruct-q4_k_m.gguf',
    approxSizeMb: 1066,
    minRamGb: 5.5,
    contextTokens: 4096,
    defaultMaxNewTokens: 420,
  );

  static const LocalModelSpec gemma2_2B = LocalModelSpec(
    id: 'gemma_2_2b_q4',
    family: 'Gemma 2',
    shortLabel: 'Gemma 2B',
    displayName: 'Gemma 2 (2B) — شرح وتحليل',
    description: 'نموذج Google قوي في الشرح والتحليل والتلخيص، يتطلب 6.5+ جيجابايت رام.',
    fileName: 'gemma-2-2b-it-Q4_K_M.gguf',
    downloadUrl:
        'https://huggingface.co/bartowski/gemma-2-2b-it-GGUF/resolve/main/gemma-2-2b-it-Q4_K_M.gguf',
    approxSizeMb: 1629,
    minRamGb: 6.5,
    contextTokens: 4096,
    defaultMaxNewTokens: 450,
    supportsSystemRole: false,
  );

  static const LocalModelSpec qwen3B = LocalModelSpec(
    id: 'qwen2_5_3b_q4',
    family: 'Qwen 2.5',
    shortLabel: 'Qwen 3B',
    displayName: 'Qwen 2.5 (3B) — احترافي',
    description: 'أعلى جودة للعربية والاستنتاج المعقد للأجهزة الرائدة (8 جيجابايت رام فأعلى).',
    fileName: 'qwen2.5-3b-instruct-q4_k_m.gguf',
    downloadUrl:
        'https://huggingface.co/Qwen/Qwen2.5-3B-Instruct-GGUF/resolve/main/qwen2.5-3b-instruct-q4_k_m.gguf',
    approxSizeMb: 2007,
    minRamGb: 7.5,
    contextTokens: 4096,
    defaultMaxNewTokens: 512,
  );

  static const EmbeddingModelSpec e5SmallQ8 = EmbeddingModelSpec(
    id: 'e5_small_q8',
    displayName: 'Multilingual E5 Small (Q8_0) — تضمين دلالي',
    description: 'نموذج تضمين عصبي متعدد اللغات (عربي/إنجليزي) لفهم المعاني والمرادفات أوفلاين (مستقل عن نموذج المحادثة).',
    fileName: 'multilingual-e5-small-q8_0.gguf',
    downloadUrl:
        'https://huggingface.co/cstr/multilingual-e5-small-GGUF/resolve/main/multilingual-e5-small-q8_0.gguf',
    approxSizeMb: 126,
    minRamGb: 3.0,
    contextTokens: 512,
    dimension: 384,
    license: 'MIT',
  );

  static const List<LocalModelSpec> all = [
    qwen15B,
    qwen05B,
    llama32_1B,
    gemma2_2B,
    qwen3B,
  ];

  static LocalModelSpec? findById(String id) {
    for (final m in all) {
      if (m.id == id) return m;
    }
    return null;
  }

  /// Detects device RAM and CPU cores safely without external native plugins.
  static Future<DeviceCapabilityProfile> detectCapabilities() async {
    final cores = max(1, Platform.numberOfProcessors);
    final threads = min(4, max(2, cores - 1));
    int totalRamMb = 4096; // Safe baseline assumption

    try {
      if (Platform.isAndroid || Platform.isLinux) {
        final memInfo = File('/proc/meminfo');
        if (await memInfo.exists()) {
          final content = await memInfo.readAsString();
          final match = RegExp(r'MemTotal:\s+(\d+)\s+kB').firstMatch(content);
          if (match != null) {
            final kb = int.tryParse(match.group(1) ?? '') ?? 0;
            if (kb > 0) totalRamMb = (kb / 1024).round();
          }
        }
      } else if (Platform.isWindows) {
        final result = await Process.run(
          'powershell',
          ['-NoProfile', '-Command', '(Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory'],
        );
        if (result.exitCode == 0) {
          final bytes = int.tryParse(result.stdout.toString().trim()) ?? 0;
          if (bytes > 0) totalRamMb = (bytes / (1024 * 1024)).round();
        }
      }
    } catch (_) {
      // Keep safe baseline if OS restricts /proc/meminfo or process inspection
    }

    return DeviceCapabilityProfile(
      totalRamMb: totalRamMb,
      cpuCores: cores,
      recommendedThreads: threads,
      platformName: Platform.operatingSystem,
    );
  }

  /// Selects the most suitable model based on actual device RAM.
  static LocalModelSpec selectAdaptiveModel(DeviceCapabilityProfile profile) {
    if (profile.totalRamMb >= 5600) {
      return qwen15B;
    }
    return qwen05B;
  }
}
