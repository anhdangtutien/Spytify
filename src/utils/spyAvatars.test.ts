import { describe, expect, it } from 'vitest';
import {
  buildSpyAvatarSvg,
  getSpyAvatarPresetId,
  getSpyAvatars,
  resolveThemedPresetAvatar,
} from './spyAvatars';

describe('spyAvatars themed preset set', () => {
  it('generates 6 distinct Light Mode and Dark Mode preset SVG avatars with distinct backgrounds', () => {
    const light = getSpyAvatars('light');
    const dark = getSpyAvatars('dark');

    expect(light).toHaveLength(6);
    expect(dark).toHaveLength(6);

    for (let i = 0; i < light.length; i += 1) {
      expect(light[i].id).toBe(dark[i].id);
      expect(light[i].svg.startsWith('data:image/svg+xml;utf8,')).toBe(true);
      expect(dark[i].svg.startsWith('data:image/svg+xml;utf8,')).toBe(true);
      expect(light[i].svg).not.toBe(dark[i].svg);
      expect(getSpyAvatarPresetId(light[i].svg)).toBe(light[i].id);
      expect(getSpyAvatarPresetId(dark[i].svg)).toBe(dark[i].id);
    }
  });

  it('adapts preset avatars on theme switch while leaving Google and uploaded avatars untouched', () => {
    const lightVinyl = buildSpyAvatarSvg('vinyl', 'light');
    const darkVinyl = buildSpyAvatarSvg('vinyl', 'dark');

    expect(resolveThemedPresetAvatar(lightVinyl, 'dark')).toBe(darkVinyl);
    expect(resolveThemedPresetAvatar(darkVinyl, 'light')).toBe(lightVinyl);

    const googleAvatar = 'https://lh3.googleusercontent.com/a/example-photo';
    const customPng = 'data:image/png;base64,iVBORw0KGgo=';
    expect(resolveThemedPresetAvatar(googleAvatar, 'light')).toBe(googleAvatar);
    expect(resolveThemedPresetAvatar(customPng, 'dark')).toBe(customPng);
    expect(getSpyAvatarPresetId(googleAvatar)).toBeNull();
  });
});
