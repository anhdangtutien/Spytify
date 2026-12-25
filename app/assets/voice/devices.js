// Tìm thiết bị theo tên. Dùng chung cho phòng thoại và trang thử thiết bị.
const SpyDevices = {
  async list() {
    return (await navigator.mediaDevices.enumerateDevices()).filter(
      // "default" và "communications" chỉ là tên khác của một thiết bị thật.
      (d) => d.deviceId !== 'default' && d.deviceId !== 'communications',
    );
  },

  /// Trình duyệt giấu tên thiết bị cho tới khi micro hoặc camera được mở.
  async unlock(constraints) {
    const stream = await navigator.mediaDevices.getUserMedia(constraints);
    stream.getTracks().forEach((track) => track.stop());
  },

  /// Mã của thiết bị tên [label], hoặc '' khi máy không còn thiết bị đó.
  async find(kind, label) {
    if (!label) return '';
    let devices = await SpyDevices.list();
    if (!devices.some((d) => d.kind === kind && d.label)) {
      try {
        await SpyDevices.unlock(kind === 'videoinput' ? { video: true } : { audio: true });
        devices = await SpyDevices.list();
      } catch {
        return '';
      }
    }
    return devices.find((d) => d.kind === kind && d.label === label)?.deviceId ?? '';
  },
};

/// Chỉnh độ to của micro trước khi gửi đi, theo kiểu bộ xử lý của LiveKit.
class SpyMicGain {
  name = 'spy-mic-gain';

  constructor(value) {
    this.value = value;
  }

  async init({ track, audioContext }) {
    this.source = audioContext.createMediaStreamSource(new MediaStream([track]));
    this.gain = audioContext.createGain();
    this.gain.gain.value = this.value;
    this.output = audioContext.createMediaStreamDestination();
    this.source.connect(this.gain).connect(this.output);
    this.processedTrack = this.output.stream.getAudioTracks()[0];
  }

  async restart(options) {
    await this.destroy();
    await this.init(options);
  }

  async destroy() {
    this.source?.disconnect();
    this.gain?.disconnect();
    this.processedTrack?.stop();
  }

  set(value) {
    this.value = value;
    if (this.gain) this.gain.gain.value = value;
  }
}
