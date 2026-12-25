// @ts-expect-error node builtins are available in Vitest runtime without @types/node
import fs from 'node:fs';
// @ts-expect-error node builtins are available in Vitest runtime without @types/node
import path from 'node:path';
// @ts-expect-error node builtins are available in Vitest runtime without @types/node
import process from 'node:process';
import { describe, expect, it } from 'vitest';
import {
  getCleanUrlAfterOAuth,
  getLandingOAuthForwardUrl,
  getOAuthCallbackError,
  hasOAuthCallbackParams,
  isGoogleOAuthSessionUser,
  resolveWebOAuthRedirectUrl,
} from './oauthRedirect';

describe('oauthRedirect helpers', () => {
  it('preserves web app subpaths such as /app/ and /mobile/ in redirectTo', () => {
    expect(
      resolveWebOAuthRedirectUrl({ origin: 'https://www.spytify.stream', pathname: '/app/' })
    ).toBe('https://www.spytify.stream/app/');
    expect(
      resolveWebOAuthRedirectUrl({ origin: 'https://www.spytify.stream', pathname: '/app' })
    ).toBe('https://www.spytify.stream/app/');
    expect(
      resolveWebOAuthRedirectUrl({ origin: 'https://www.spytify.stream', pathname: '/app/index.html' })
    ).toBe('https://www.spytify.stream/app/');
    expect(
      resolveWebOAuthRedirectUrl({ origin: 'https://www.spytify.stream', pathname: '/mobile' })
    ).toBe('https://www.spytify.stream/mobile/');
    expect(
      resolveWebOAuthRedirectUrl({ origin: 'https://www.spytify.stream', pathname: '/' })
    ).toBe('https://www.spytify.stream/');
    expect(
      resolveWebOAuthRedirectUrl({ origin: 'http://localhost:1420', pathname: '/' })
    ).toBe('http://localhost:1420/');
  });

  it('detects OAuth callback payloads and errors without false positives on normal URLs', () => {
    expect(hasOAuthCallbackParams({ search: '?code=abc-123', hash: '' })).toBe(true);
    expect(hasOAuthCallbackParams({ search: '', hash: '#access_token=tok&token_type=bearer' })).toBe(true);
    expect(
      hasOAuthCallbackParams({ search: '?error=access_denied&error_description=User+cancelled', hash: '' })
    ).toBe(true);
    expect(hasOAuthCallbackParams({ search: '', hash: '#error=server_error' })).toBe(true);

    expect(hasOAuthCallbackParams({ search: '?lang=en', hash: '#download' })).toBe(false);
    expect(hasOAuthCallbackParams({ search: '', hash: '' })).toBe(false);

    expect(
      getOAuthCallbackError({ search: '?error=access_denied&error_description=Cancelled%20login', hash: '' })
    ).toBe('Cancelled login');
    expect(getOAuthCallbackError({ search: '', hash: '#error=access_denied' })).toBe('access_denied');
    expect(getOAuthCallbackError({ search: '?code=pkce_123', hash: '' })).toBeNull();
  });

  it('cleans OAuth query/hash params while preserving /app/ and non-OAuth params', () => {
    expect(
      getCleanUrlAfterOAuth({ pathname: '/app/', search: '?code=pkce_123&state=xyz', hash: '' })
    ).toBe('/app/');
    expect(
      getCleanUrlAfterOAuth({ pathname: '/app/', search: '?view=jam&code=pkce_123', hash: '' })
    ).toBe('/app/?view=jam');
    expect(
      getCleanUrlAfterOAuth({ pathname: '/app/', search: '', hash: '#access_token=aaa&refresh_token=bbb' })
    ).toBe('/app/');
    expect(
      getCleanUrlAfterOAuth({ pathname: '/app/', search: '', hash: '#room-section' })
    ).toBe('/app/#room-section');
  });

  it('forwards root landing page OAuth callbacks into /app/ (or saved /mobile/) without looping', () => {
    expect(
      getLandingOAuthForwardUrl({ pathname: '/', search: '?code=pkce_123', hash: '' })
    ).toBe('./app/?code=pkce_123');
    expect(
      getLandingOAuthForwardUrl({ pathname: '/', search: '', hash: '#access_token=aaa&refresh_token=bbb' })
    ).toBe('./app/#access_token=aaa&refresh_token=bbb');
    expect(
      getLandingOAuthForwardUrl({ pathname: '/index.html', search: '?code=pkce_123', hash: '' }, '/mobile')
    ).toBe('/mobile/?code=pkce_123');

    expect(getLandingOAuthForwardUrl({ pathname: '/', search: '?lang=en', hash: '#download' })).toBeNull();
    expect(getLandingOAuthForwardUrl({ pathname: '/app/', search: '?code=pkce_123', hash: '' })).toBeNull();
  });

  it('keeps an early OAuth callback forwarder script inside website/index.html', () => {
    const landingHtml = fs.readFileSync(
      path.resolve(process.cwd(), 'website', 'index.html'),
      'utf8'
    );
    expect(landingHtml).toContain("searchParams.has('code')");
    expect(landingHtml).toContain("hashParams.has('access_token')");
    expect(landingHtml).toContain('window.location.replace');
    expect(landingHtml).toContain('./app/');
  });

  it('rejects email OTP sessions and password-reset flows in isGoogleOAuthSessionUser', () => {
    expect(isGoogleOAuthSessionUser({ app_metadata: { provider: 'email' } })).toBe(false);
    expect(isGoogleOAuthSessionUser({ app_metadata: { provider: 'google' } }, true)).toBe(false);
    expect(isGoogleOAuthSessionUser({ app_metadata: { provider: 'google' } }, false)).toBe(true);
    expect(isGoogleOAuthSessionUser({ app_metadata: { providers: ['google'] } })).toBe(true);
    expect(isGoogleOAuthSessionUser(null)).toBe(false);
    expect(isGoogleOAuthSessionUser({})).toBe(false);
  });
});
