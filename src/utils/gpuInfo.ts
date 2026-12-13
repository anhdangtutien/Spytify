/**
 * Best-effort GPU information from WebGL. Used by the Settings screen to show
 * which renderer WebView2 is actually using for compositing/canvas work.
 */
export interface GpuInfo {
  webgl: boolean;
  renderer: string | null;
  vendor: string | null;
}

export function detectGpuInfo(): GpuInfo {
  if (typeof document === 'undefined') return { webgl: false, renderer: null, vendor: null };
  try {
    const canvas = document.createElement('canvas');
    const gl =
      (canvas.getContext('webgl2') as WebGL2RenderingContext | null) ||
      (canvas.getContext('webgl') as WebGLRenderingContext | null);
    if (!gl) return { webgl: false, renderer: null, vendor: null };
    const ext = gl.getExtension('WEBGL_debug_renderer_info');
    const renderer = ext ? gl.getParameter(ext.UNMASKED_RENDERER_WEBGL) : gl.getParameter(gl.RENDERER);
    const vendor = ext ? gl.getParameter(ext.UNMASKED_VENDOR_WEBGL) : gl.getParameter(gl.VENDOR);
    canvas.width = 0;
    canvas.height = 0;
    return {
      webgl: true,
      renderer: renderer ? String(renderer) : null,
      vendor: vendor ? String(vendor) : null,
    };
  } catch {
    return { webgl: false, renderer: null, vendor: null };
  }
}
/**
 * Condenses the verbose WebGL/ANGLE renderer string into a short GPU label,
 * e.g. "ANGLE (NVIDIA, NVIDIA GeForce RTX 4070 Laptop GPU (0x2860) Direct3D11
 * vs_5_0 ps_5_0, D3D11)" -> "NVIDIA GeForce RTX 4070 Laptop GPU".
 */
export function shortGpuName(info: GpuInfo): string {
  const raw = (info.renderer || '').trim();
  if (!raw) return info.vendor ? shortGpuName({ webgl: info.webgl, renderer: info.vendor, vendor: null }) : 'GPU';

  let candidate = raw;
  const angle = raw.match(/^ANGLE\s*\(([\s\S]*)\)\s*$/i);
  if (angle) {
    candidate =
      angle[1]
        .replace(/,\s*(D3D\d+|Direct3D[\d.]+|vs_[\d_]+|ps_[\d_]+|OpenGL[^,]*|Metal[^,]*|Vulkan[^,]*)\s*$/i, '')
        .split(/,(?!\s*\d)/)
        .map(part => part.trim())
        .filter(part => part && !/^(unspecified|unknown|version|default)\b/i.test(part))
        .reduce((best, part) => (part.length > best.length ? part : best), '') || angle[1];
  }

  candidate = candidate
    .replace(/\s*\(\s*0x[0-9a-f]+[^)]*\)/gi, '')
    .replace(/\bDirect3D[\d.]*\b/gi, '')
    .replace(/\bvs_[\d_]+\b/gi, '')
    .replace(/\bps_[\d_]+\b/gi, '')
    .replace(/\bD3D\d+\b.*$/i, '')
    .replace(/\s*,\s*$/g, '')
    .replace(/\s{2,}/g, ' ')
    .trim();

  const vendor = (info.vendor || '').toLowerCase();
  const cleaned = vendor ? candidate.replace(new RegExp('^' + vendor + '[^,]*,\\s*', 'i'), '').trim() || candidate : candidate;
  if (!cleaned) return 'GPU';
  return cleaned.length > 48 ? cleaned.slice(0, 47) + '…' : cleaned;
}