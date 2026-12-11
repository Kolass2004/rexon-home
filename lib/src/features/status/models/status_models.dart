class ServiceOriginInfo {
  final String address;
  final bool available;

  const ServiceOriginInfo({required this.address, required this.available});

  factory ServiceOriginInfo.fromJson(Map<String, dynamic> json) {
    return ServiceOriginInfo(
      address: (json['address'] as String?) ?? '',
      available: json['available'] == true,
    );
  }
}

class ServicePublicInfo {
  final String url;
  final bool monitored;
  final String? note;

  const ServicePublicInfo({
    required this.url,
    required this.monitored,
    this.note,
  });

  factory ServicePublicInfo.fromJson(Map<String, dynamic> json) {
    return ServicePublicInfo(
      url: (json['url'] as String?) ?? '',
      monitored: json['monitored'] == true,
      note: json['note'] as String?,
    );
  }
}

class ServiceStatusInfo {
  final String key;
  final String status;
  final String description;
  final String? reason;
  final String? serviceName;
  final bool? running;
  final ServiceOriginInfo? origin;
  final ServicePublicInfo? publicInfo;

  const ServiceStatusInfo({
    required this.key,
    required this.status,
    required this.description,
    this.reason,
    this.serviceName,
    this.running,
    this.origin,
    this.publicInfo,
  });

  bool get isOperational => status == 'available' || status == 'online';
  bool get isDegraded => status == 'issues' || status == 'degraded';
  bool get isSshService =>
      (origin?.address.endsWith(':22') ?? false) ||
      description.toLowerCase().contains('ssh');

  factory ServiceStatusInfo.fromJson(String key, Map<String, dynamic> json) {
    return ServiceStatusInfo(
      key: key,
      status: (json['status'] as String?) ?? 'unknown',
      description: (json['description'] as String?) ?? key,
      reason: json['reason'] as String?,
      serviceName: json['service'] as String?,
      running: json['running'] as bool?,
      origin: json['origin'] is Map<String, dynamic>
          ? ServiceOriginInfo.fromJson(json['origin'] as Map<String, dynamic>)
          : null,
      publicInfo: json['public'] is Map<String, dynamic>
          ? ServicePublicInfo.fromJson(json['public'] as Map<String, dynamic>)
          : null,
    );
  }
}

class MemoryDiskMetric {
  final String used;
  final String total;
  final int usedBytes;
  final int totalBytes;
  final double? usedPercent;

  const MemoryDiskMetric({
    required this.used,
    required this.total,
    required this.usedBytes,
    required this.totalBytes,
    this.usedPercent,
  });

  double get percent {
    if (usedPercent != null) return usedPercent!.clamp(0, 100);
    if (totalBytes > 0) {
      return ((usedBytes / totalBytes) * 100).clamp(0, 100);
    }
    return 0;
  }

  factory MemoryDiskMetric.fromJson(Map<String, dynamic> json) {
    return MemoryDiskMetric(
      used: (json['used'] as String?) ?? '0G',
      total: (json['total'] as String?) ?? '0G',
      usedBytes: (json['used_bytes'] as num?)?.toInt() ?? 0,
      totalBytes: (json['total_bytes'] as num?)?.toInt() ?? 0,
      usedPercent: (json['used_percent'] as num?)?.toDouble(),
    );
  }
}

class NetworkTelemetry {
  final String interfaceName;
  final double downlinkMbps;
  final double uplinkMbps;

  const NetworkTelemetry({
    required this.interfaceName,
    required this.downlinkMbps,
    required this.uplinkMbps,
  });

  factory NetworkTelemetry.fromJson(Map<String, dynamic> json) {
    return NetworkTelemetry(
      interfaceName: (json['interface'] as String?) ?? 'eth0',
      downlinkMbps: (json['downlink_mbps'] as num?)?.toDouble() ?? 0.0,
      uplinkMbps: (json['uplink_mbps'] as num?)?.toDouble() ?? 0.0,
    );
  }
}

class SystemTelemetry {
  final String uptime;
  final String cpuUsageRaw;
  final double cpuPercent;
  final MemoryDiskMetric? ram;
  final MemoryDiskMetric? disk;
  final String? temperature;
  final String? cpuTemp;
  final String? gpuTemp;
  final NetworkTelemetry? network;
  final int? batteryPercent;
  final String? batteryStatus;
  final bool acOnline;
  final String? powerSource;

  const SystemTelemetry({
    required this.uptime,
    required this.cpuUsageRaw,
    required this.cpuPercent,
    this.ram,
    this.disk,
    this.temperature,
    this.cpuTemp,
    this.gpuTemp,
    this.network,
    this.batteryPercent,
    this.batteryStatus,
    this.acOnline = true,
    this.powerSource,
  });

  factory SystemTelemetry.fromJson(Map<String, dynamic> json) {
    final cpuRaw = json['cpu_usage']?.toString() ?? '0%';
    final cpuNum =
        double.tryParse(cpuRaw.replaceAll(RegExp(r'[^0-9.]'), '')) ?? 0.0;

    final temps = json['temperatures'] is Map<String, dynamic>
        ? json['temperatures'] as Map<String, dynamic>
        : null;
    final battery = json['battery'] is Map<String, dynamic>
        ? json['battery'] as Map<String, dynamic>
        : null;
    final power = json['power'] is Map<String, dynamic>
        ? json['power'] as Map<String, dynamic>
        : null;

    return SystemTelemetry(
      uptime: (json['uptime'] as String?) ?? '',
      cpuUsageRaw: cpuRaw,
      cpuPercent: cpuNum.clamp(0, 100),
      ram: json['ram'] is Map<String, dynamic>
          ? MemoryDiskMetric.fromJson(json['ram'] as Map<String, dynamic>)
          : null,
      disk: json['disk'] is Map<String, dynamic>
          ? MemoryDiskMetric.fromJson(json['disk'] as Map<String, dynamic>)
          : null,
      temperature: json['temperature']?.toString(),
      cpuTemp: temps?['cpu']?.toString(),
      gpuTemp: temps?['gpu']?.toString(),
      network: json['network'] is Map<String, dynamic>
          ? NetworkTelemetry.fromJson(json['network'] as Map<String, dynamic>)
          : null,
      batteryPercent: (battery?['percent'] as num?)?.toInt(),
      batteryStatus: battery?['status'] as String?,
      acOnline: power?['ac_online'] as bool? ?? true,
      powerSource: power?['source'] as String?,
    );
  }
}

class ApiStatusPayload {
  final String status;
  final int serviceCount;
  final List<ServiceStatusInfo> services;
  final SystemTelemetry? system;
  final String? lastCheckedAt;
  final double? cacheAgeSeconds;

  const ApiStatusPayload({
    required this.status,
    required this.serviceCount,
    required this.services,
    this.system,
    this.lastCheckedAt,
    this.cacheAgeSeconds,
  });

  int get availableCount => services.where((s) => s.isOperational).length;
  int get offlineCount => services.where((s) => !s.isOperational).length;

  String get globalLabel {
    if (services.isNotEmpty && offlineCount == services.length) {
      return 'Major Outage';
    }
    if (offlineCount > 0) {
      return 'Partial Outage';
    }
    if (status != 'available') {
      return 'System Issues Detected';
    }
    return 'All Systems Operational';
  }

  factory ApiStatusPayload.fromJson(Map<String, dynamic> json) {
    final rawServices = json['services'];
    final parsedServices = <ServiceStatusInfo>[];
    if (rawServices is Map<String, dynamic>) {
      rawServices.forEach((key, value) {
        if (value is Map<String, dynamic>) {
          parsedServices.add(ServiceStatusInfo.fromJson(key, value));
        }
      });
    }

    return ApiStatusPayload(
      status: (json['status'] as String?) ?? 'unknown',
      serviceCount: (json['service_count'] as num?)?.toInt() ??
          parsedServices.length,
      services: parsedServices,
      system: json['system'] is Map<String, dynamic>
          ? SystemTelemetry.fromJson(json['system'] as Map<String, dynamic>)
          : null,
      lastCheckedAt: json['last_checked_at'] as String?,
      cacheAgeSeconds: (json['cache_age_seconds'] as num?)?.toDouble(),
    );
  }
}

class TelemetrySample {
  final DateTime timestamp;
  final double cpu;
  final double ram;
  final double disk;

  const TelemetrySample({
    required this.timestamp,
    required this.cpu,
    required this.ram,
    required this.disk,
  });
}

