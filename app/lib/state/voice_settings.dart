/// Micro, loa, camera và cách xử lý tiếng đã chọn cho phòng thoại.
///
/// Thiết bị nhớ theo tên, vì mã thiết bị của trình duyệt đổi mỗi lần mở app.
/// Tên rỗng nghĩa là dùng thiết bị mặc định của Windows.
class VoiceSettings {
  const VoiceSettings({
    this.micLabel = '',
    this.speakerLabel = '',
    this.cameraLabel = '',
    this.micVolume = 1,
    this.speakerVolume = 1,
    this.noiseSuppression = true,
    this.echoCancellation = true,
  });

  factory VoiceSettings.fromJson(Map<dynamic, dynamic> json) {
    String label(String key) => json[key] is String ? json[key] as String : '';
    double volume(String key) =>
        json[key] is num ? (json[key] as num).toDouble().clamp(0.0, 2.0) : 1;
    return VoiceSettings(
      micLabel: label('micLabel'),
      speakerLabel: label('speakerLabel'),
      cameraLabel: label('cameraLabel'),
      micVolume: volume('micVolume'),
      speakerVolume: volume('speakerVolume'),
      noiseSuppression: json['noiseSuppression'] != false,
      echoCancellation: json['echoCancellation'] != false,
    );
  }

  final String micLabel;
  final String speakerLabel;
  final String cameraLabel;

  /// 1 là mức gốc, tối đa 2.
  final double micVolume;
  final double speakerVolume;
  final bool noiseSuppression;
  final bool echoCancellation;

  VoiceSettings copyWith({
    String? micLabel,
    String? speakerLabel,
    String? cameraLabel,
    double? micVolume,
    double? speakerVolume,
    bool? noiseSuppression,
    bool? echoCancellation,
  }) => VoiceSettings(
    micLabel: micLabel ?? this.micLabel,
    speakerLabel: speakerLabel ?? this.speakerLabel,
    cameraLabel: cameraLabel ?? this.cameraLabel,
    micVolume: micVolume ?? this.micVolume,
    speakerVolume: speakerVolume ?? this.speakerVolume,
    noiseSuppression: noiseSuppression ?? this.noiseSuppression,
    echoCancellation: echoCancellation ?? this.echoCancellation,
  );

  Map<String, Object> toJson() => {
    'micLabel': micLabel,
    'speakerLabel': speakerLabel,
    'cameraLabel': cameraLabel,
    'micVolume': micVolume,
    'speakerVolume': speakerVolume,
    'noiseSuppression': noiseSuppression,
    'echoCancellation': echoCancellation,
  };
}

/// Thiết bị máy đang có, do trang thử thiết bị báo về.
class VoiceDevices {
  const VoiceDevices({
    this.mics = const [],
    this.speakers = const [],
    this.cameras = const [],
  });

  factory VoiceDevices.fromJson(Map<dynamic, dynamic> json) {
    List<String> labels(String key) => [
      if (json[key] is List)
        for (final item in json[key] as List)
          if ('$item'.trim().isNotEmpty) '$item',
    ];
    return VoiceDevices(
      mics: labels('mics'),
      speakers: labels('speakers'),
      cameras: labels('cameras'),
    );
  }

  final List<String> mics;
  final List<String> speakers;
  final List<String> cameras;
}
