import { describe, expect, it } from 'vitest';
import { sanitizeExternalUrl } from './safeExternalUrl';

describe('sanitizeExternalUrl', () => {
  it('accepts https and mailto URLs', () => {
    expect(sanitizeExternalUrl('https://github.com/anhdangtutien/Spytify')).toBe(
      'https://github.com/anhdangtutien/Spytify'
    );
    expect(sanitizeExternalUrl('mailto:support@spytify.stream')).toBe('mailto:support@spytify.stream');
  });

  it('blocks dangerous schemes', () => {
    expect(sanitizeExternalUrl('javascript:alert(1)')).toBeNull();
    expect(sanitizeExternalUrl('file:///C:/Windows/System32/calc.exe')).toBeNull();
    expect(sanitizeExternalUrl('data:text/html,<script>alert(1)</script>')).toBeNull();
    expect(sanitizeExternalUrl('ms-settings:display')).toBeNull();
  });

  it('only allows http when explicitly requested', () => {
    expect(sanitizeExternalUrl('http://localhost:3000')).toBeNull();
    expect(sanitizeExternalUrl('http://localhost:3000', { allowHttp: true })).toBe('http://localhost:3000/');
  });

  it('enforces host allowlists when provided', () => {
    expect(sanitizeExternalUrl('https://spytify.stream/app', { allowedHosts: ['spytify.stream'] })).toBe(
      'https://spytify.stream/app'
    );
    expect(sanitizeExternalUrl('https://evil.example/app', { allowedHosts: ['spytify.stream'] })).toBeNull();
  });

  it('rejects empty and oversized input', () => {
    expect(sanitizeExternalUrl('')).toBeNull();
    expect(sanitizeExternalUrl(null)).toBeNull();
    expect(sanitizeExternalUrl(`https://example.com/${'a'.repeat(2100)}`)).toBeNull();
  });
});