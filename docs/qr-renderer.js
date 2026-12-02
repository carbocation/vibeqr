// Vector SVG renderer, contrast analytics, presets, two-tone & module-baked badge engine, and PNG rasterizer.
// 1:1 mirror of VibeQR/Engine/QRStyle.swift, QRBadgeProcessor.swift & QRSVGRenderer.swift.

import { ModuleRole, centerCutout } from './qr-engine.js';

export const BUILT_IN_SHAPES = [
  {
    id: 'heart',
    name: 'Heart',
    evenOdd: false,
    path: 'M50 88 C47 85 10 61 10 34 C10 19 21 10 34 10 C42 10 47 14 50 20 C53 14 58 10 66 10 C79 10 90 19 90 34 C90 61 53 85 50 88 Z',
  },
  {
    id: 'pulse',
    name: 'Heart ECG',
    evenOdd: true,
    path: 'M50 88 C47 85 10 61 10 34 C10 19 21 10 34 10 C42 10 47 14 50 20 C53 14 58 10 66 10 C79 10 90 19 90 34 C90 61 53 85 50 88 Z M16 44 H35 L42 29 L51 60 L59 38 L65 44 H84 V51 H62 L58 47 L50 71 L41 42 L38 51 H16 Z',
  },
  {
    id: 'cross',
    name: 'Medical',
    evenOdd: false,
    path: 'M38 12 H62 A6 6 0 0 1 68 18 V32 H82 A6 6 0 0 1 88 38 V62 A6 6 0 0 1 82 68 H68 V82 A6 6 0 0 1 62 88 H38 A6 6 0 0 1 32 82 V68 H18 A6 6 0 0 1 12 62 V38 A6 6 0 0 1 18 32 H32 V18 A6 6 0 0 1 38 12 Z',
  },
  {
    id: 'star',
    name: 'Star',
    evenOdd: false,
    path: 'M50 8 L61 36 L91 38 L68 57 L75 87 L50 71 L25 87 L32 57 L9 38 L39 36 Z',
  },
  {
    id: 'shield',
    name: 'Shield',
    evenOdd: false,
    path: 'M50 8 L84 21 V48 C84 70 69 85 50 92 C31 85 16 70 16 48 V21 Z',
  },
  {
    id: 'sparkle',
    name: 'Sparkle',
    evenOdd: false,
    path: 'M50 6 Q54 46 94 50 Q54 54 50 94 Q46 54 6 50 Q46 46 50 6 Z',
  },
  {
    id: 'leaf',
    name: 'Leaf',
    evenOdd: true,
    path: 'M84 14 C46 14 16 34 16 76 C16 80 18 84 22 84 C64 84 86 56 84 14 Z M26 74 C38 58 52 44 70 30 L74 34 C56 48 42 62 30 78 Z',
  },
  {
    id: 'wifi',
    name: 'Wi-Fi',
    evenOdd: false,
    path: 'M50 70 A8 8 0 1 0 50 86 A8 8 0 1 0 50 70 Z M31 59 A27 27 0 0 1 69 59 L62 66 A17 17 0 0 0 38 66 Z M18 46 A45 45 0 0 1 82 46 L75 53 A35 35 0 0 0 25 53 Z M7 34 A61 61 0 0 1 93 34 L86 41 A51 51 0 0 0 14 41 Z',
  },
];

export function getBuiltInShape(id) {
  return BUILT_IN_SHAPES.find((s) => s.id === id) || BUILT_IN_SHAPES[0];
}

export const STYLE_PRESETS = [
  {
    id: 'classic',
    name: 'Classic',
    swatchStart: '#000000',
    swatchEnd: '#000000',
    swatchBackground: '#FFFFFF',
    patch: {
      moduleStyle: 'square',
      eyeStyle: 'square',
      foregroundColor: '#000000',
      useGradient: false,
      useCustomEyeColor: false,
      backgroundColor: '#FFFFFF',
      transparentBackground: false,
    },
  },
  {
    id: 'ink',
    name: 'Modern Ink',
    swatchStart: '#141724',
    swatchEnd: '#141724',
    swatchBackground: '#FFFFFF',
    patch: {
      moduleStyle: 'connected',
      eyeStyle: 'rounded',
      foregroundColor: '#141724',
      useGradient: false,
      useCustomEyeColor: false,
      backgroundColor: '#FFFFFF',
      transparentBackground: false,
    },
  },
  {
    id: 'ocean',
    name: 'Ocean',
    swatchStart: '#0F2C59',
    swatchEnd: '#0D9488',
    swatchBackground: '#F8FAFC',
    patch: {
      moduleStyle: 'dots',
      eyeStyle: 'circle',
      foregroundColor: '#0F2C59',
      useGradient: true,
      gradientEndColor: '#0D9488',
      gradientDirection: 'diagonal',
      useCustomEyeColor: true,
      eyeColor: '#0F2C59',
      backgroundColor: '#F8FAFC',
      transparentBackground: false,
    },
  },
  {
    id: 'sunset',
    name: 'Sunset',
    swatchStart: '#9D174D',
    swatchEnd: '#EA580C',
    swatchBackground: '#FFFBF7',
    patch: {
      moduleStyle: 'classy',
      eyeStyle: 'leaf',
      foregroundColor: '#9D174D',
      useGradient: true,
      gradientEndColor: '#EA580C',
      gradientDirection: 'diagonal',
      useCustomEyeColor: true,
      eyeColor: '#831843',
      backgroundColor: '#FFFBF7',
      transparentBackground: false,
    },
  },
  {
    id: 'forest',
    name: 'Forest',
    swatchStart: '#14532D',
    swatchEnd: '#15803D',
    swatchBackground: '#F7FDF9',
    patch: {
      moduleStyle: 'rounded',
      eyeStyle: 'rounded',
      foregroundColor: '#14532D',
      useGradient: true,
      gradientEndColor: '#15803D',
      gradientDirection: 'vertical',
      useCustomEyeColor: false,
      backgroundColor: '#F7FDF9',
      transparentBackground: false,
    },
  },
  {
    id: 'midnight',
    name: 'Midnight',
    swatchStart: '#F8FAFC',
    swatchEnd: '#93C5FD',
    swatchBackground: '#0F172A',
    patch: {
      moduleStyle: 'connected',
      eyeStyle: 'rounded',
      foregroundColor: '#F8FAFC',
      useGradient: true,
      gradientEndColor: '#93C5FD',
      gradientDirection: 'diagonal',
      useCustomEyeColor: false,
      backgroundColor: '#0F172A',
      transparentBackground: false,
    },
  },
];

export function parseHex(hex) {
  const cleaned = String(hex || '#000000').replace('#', '').trim();
  const full =
    cleaned.length === 3
      ? cleaned.split('').map((c) => c + c).join('')
      : cleaned.padEnd(6, '0').slice(0, 6);
  const num = parseInt(full, 16);
  return {
    r: ((num >>> 16) & 0xff) / 255,
    g: ((num >>> 8) & 0xff) / 255,
    b: (num & 0xff) / 255,
  };
}

export function relativeLuminance(hex) {
  const { r, g, b } = parseHex(hex);
  const lin = (c) => (c <= 0.03928 ? c / 12.92 : Math.pow((c + 0.055) / 1.055, 2.4));
  return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b);
}

export function contrastRatio(hexA, hexB) {
  const l1 = relativeLuminance(hexA);
  const l2 = relativeLuminance(hexB);
  return (Math.max(l1, l2) + 0.05) / (Math.min(l1, l2) + 0.05);
}

export function hasActiveBadge(style) {
  if (style.badgeKind === 'shape') return true;
  if (style.badgeKind === 'text') return Boolean((style.badgeText || '').trim());
  if (style.badgeKind === 'image') return Boolean(style.badgeImageDataUrl);
  return false;
}

export function isBakedIntoModules(style) {
  return (
    hasActiveBadge(style) &&
    (style.badgeKind === 'image' || style.badgeKind === 'shape') &&
    style.badgeRenderStyle === 'bakedIn'
  );
}

export function effectiveErrorCorrection(style) {
  return hasActiveBadge(style) ? 'H' : style.errorCorrection;
}

export function effectiveMinVersion(style) {
  if (!hasActiveBadge(style)) return 1;
  return isBakedIntoModules(style) ? 6 : 3;
}

export function effectiveBadgeFraction(style) {
  const maxFrac = isBakedIntoModules(style) ? 0.5 : 0.26;
  return hasActiveBadge(style) ? Math.min(Math.max(style.badgeScale, 0.14), maxFrac) : 0;
}

export function effectiveBadgeAspectRatio(style) {
  if (!hasActiveBadge(style)) return 1.0;
  if (style.badgeKind === 'image') {
    if (style.badgeShape === 'circle' && !isBakedIntoModules(style)) {
      return 1.0;
    }
    const r = Number(style.badgeImageAspectRatio || 1.0);
    return Math.min(Math.max(Number.isFinite(r) && r > 0 ? r : 1.0, 0.35), 3.2);
  }
  return 1.0;
}

export function analyzeScannability(style, rsBudget = null) {
  let minContrast = contrastRatio(style.foregroundColor, style.backgroundColor);
  if (style.useGradient) {
    minContrast = Math.min(minContrast, contrastRatio(style.gradientEndColor, style.backgroundColor));
  }
  if (style.useCustomEyeColor) {
    minContrast = Math.min(minContrast, contrastRatio(style.eyeColor, style.backgroundColor));
  }

  const fgLum = style.useGradient
    ? Math.max(relativeLuminance(style.foregroundColor), relativeLuminance(style.gradientEndColor))
    : relativeLuminance(style.foregroundColor);
  const isInverted = fgLum > relativeLuminance(style.backgroundColor);

  const warnings = [];
  if (!style.transparentBackground) {
    if (minContrast < 3.0) {
      warnings.push(`Low contrast (${minContrast.toFixed(1)}:1). Aim for at least 4.5:1.`);
    } else if (minContrast < 4.5) {
      warnings.push(`Moderate contrast (${minContrast.toFixed(1)}:1). May struggle in dim light.`);
    }
    if (isInverted) {
      warnings.push('Light-on-dark codes scan on modern phones, but some older readers expect dark-on-light.');
    }
  }
  if (style.quietZone < 2) {
    warnings.push('Quiet zone under 2 modules can make cameras miss the code boundary.');
  }
  if (isBakedIntoModules(style) && rsBudget) {
    if (!rsBudget.isDecodable) {
      warnings.push(
        `Logo exceeds Reed-Solomon error correction (${rsBudget.maxBlockErrors}/${rsBudget.maxCorrectablePerBlock} codewords in worst block). Reduce size to scan reliably.`
      );
    } else if (rsBudget.utilization > 0.78) {
      warnings.push(
        `Tight error-correction headroom (${rsBudget.maxBlockErrors}/${rsBudget.maxCorrectablePerBlock} codewords used). May need good lighting to scan.`
      );
    }
  } else if (hasActiveBadge(style) && style.badgeScale > (isBakedIntoModules(style) ? 0.35 : 0.24)) {
    warnings.push('Large center badges reduce error-correction headroom.');
  }

  return { minContrast, isInverted, warnings, rsBudget };
}

// MARK: - Two-Tone Thresholding & Baked Module Overlay (mirrors QRBadgeProcessor.swift)

export function classifyInkMask(rgba, width, height, threshold = 0.5, invert = false) {
  const count = width * height;
  let hasTransparency = false;
  let minOpaqueLum = 1.0;
  let maxOpaqueLum = 0.0;
  let opaqueCount = 0;

  for (let i = 0; i < count; i++) {
    const p = i * 4;
    const a = rgba[p + 3] / 255;
    if (a < 0.78) hasTransparency = true;
    if (a >= 0.5) {
      const r = rgba[p] / 255;
      const g = rgba[p + 1] / 255;
      const b = rgba[p + 2] / 255;
      const lum = 0.2126 * r + 0.7152 * g + 0.0722 * b;
      if (lum < minOpaqueLum) minOpaqueLum = lum;
      if (lum > maxOpaqueLum) maxOpaqueLum = lum;
      opaqueCount++;
    }
  }

  const isFlatTransparentSilhouette = hasTransparency && opaqueCount > 0 && maxOpaqueLum - minOpaqueLum < 0.25;
  const clampedThresh = Math.min(Math.max(threshold, 0.08), 0.92);
  const mask = new Uint8Array(count);

  for (let i = 0; i < count; i++) {
    const p = i * 4;
    const a = rgba[p + 3] / 255;
    let isInk = false;
    if (isFlatTransparentSilhouette) {
      isInk = a >= clampedThresh;
    } else if (hasTransparency) {
      if (a >= 0.35) {
        const lum = (0.2126 * rgba[p] + 0.7152 * rgba[p + 1] + 0.0722 * rgba[p + 2]) / 255;
        isInk = 1.0 - lum >= clampedThresh;
      }
    } else {
      const lum = (0.2126 * rgba[p] + 0.7152 * rgba[p + 1] + 0.0722 * rgba[p + 2]) / 255;
      isInk = 1.0 - lum >= clampedThresh;
    }
    mask[i] = (invert ? !isInk : isInk) ? 1 : 0;
  }
  return mask;
}

export function buildBakedOverlayFromMask(matrix, cutout, logoMask) {
  const bakedDark = new Set();
  const cleared = new Set();
  const cols = cutout.width;
  const rows = cutout.height;

  const isProtected = (x, y) => {
    const role = matrix.role(x, y);
    return (
      role === ModuleRole.FINDER ||
      role === ModuleRole.SEPARATOR ||
      role === ModuleRole.ALIGNMENT ||
      role === ModuleRole.FORMAT ||
      role === ModuleRole.TIMING ||
      role === ModuleRole.VERSION
    );
  };

  for (let dy = 0; dy < rows; dy++) {
    for (let dx = 0; dx < cols; dx++) {
      const gx = cutout.minX + dx;
      const gy = cutout.minY + dy;
      if (isProtected(gx, gy)) continue;
      if (logoMask[dy * cols + dx]) {
        bakedDark.add(gy * matrix.size + gx);
      }
    }
  }

  for (let dy = 0; dy < rows; dy++) {
    for (let dx = 0; dx < cols; dx++) {
      if (!logoMask[dy * cols + dx]) continue;
      const gx = cutout.minX + dx;
      const gy = cutout.minY + dy;
      if (isProtected(gx, gy) && !matrix.isDark(gx, gy)) continue;
      for (let oy = -1; oy <= 1; oy++) {
        for (let ox = -1; ox <= 1; ox++) {
          const nx = gx + ox;
          const ny = gy + oy;
          if (nx < 0 || nx >= matrix.size || ny < 0 || ny >= matrix.size) continue;
          if (isProtected(nx, ny)) continue;
          const nIdx = ny * matrix.size + nx;
          if (!bakedDark.has(nIdx)) cleared.add(nIdx);
        }
      }
    }
  }

  return { size: matrix.size, bakedDark, cleared };
}

export function makeTwoToneDataUrl(imgElement, foregroundHex, threshold = 0.5, invert = false, maxDim = 512) {
  if (!imgElement || !imgElement.naturalWidth || !imgElement.naturalHeight) return null;
  const scale = Math.min(1, maxDim / Math.max(imgElement.naturalWidth, imgElement.naturalHeight));
  const w = Math.max(1, Math.round(imgElement.naturalWidth * scale));
  const h = Math.max(1, Math.round(imgElement.naturalHeight * scale));

  const canvas = document.createElement('canvas');
  canvas.width = w;
  canvas.height = h;
  const ctx = canvas.getContext('2d', { willReadFrequently: true });
  ctx.drawImage(imgElement, 0, 0, w, h);
  const imgData = ctx.getImageData(0, 0, w, h);
  const mask = classifyInkMask(imgData.data, w, h, threshold, invert);

  const { r, g, b } = parseHex(foregroundHex);
  const fgR = Math.round(r * 255);
  const fgG = Math.round(g * 255);
  const fgB = Math.round(b * 255);

  const out = ctx.createImageData(w, h);
  for (let i = 0; i < w * h; i++) {
    if (mask[i]) {
      const p = i * 4;
      out.data[p] = fgR;
      out.data[p + 1] = fgG;
      out.data[p + 2] = fgB;
      out.data[p + 3] = 255;
    }
  }
  ctx.putImageData(out, 0, 0);
  return canvas.toDataURL('image/png');
}

export function sampleImageToModuleMask(imgElement, cols, rows, threshold = 0.5, invert = false) {
  if (!imgElement || !imgElement.naturalWidth || !imgElement.naturalHeight) {
    return new Uint8Array(cols * rows);
  }
  const superScale = 4;
  const w = cols * superScale;
  const h = rows * superScale;
  const canvas = document.createElement('canvas');
  canvas.width = w;
  canvas.height = h;
  const ctx = canvas.getContext('2d', { willReadFrequently: true });

  const imgAspect = imgElement.naturalWidth / imgElement.naturalHeight;
  const dstAspect = w / h;
  let dw = w;
  let dh = h;
  let dx = 0;
  let dy = 0;
  if (imgAspect > dstAspect) {
    dh = w / imgAspect;
    dy = (h - dh) / 2;
  } else {
    dw = h * imgAspect;
    dx = (w - dw) / 2;
  }
  ctx.drawImage(imgElement, dx, dy, dw, dh);
  const rgba = ctx.getImageData(0, 0, w, h).data;
  const fineMask = classifyInkMask(rgba, w, h, threshold, invert);

  const result = new Uint8Array(cols * rows);
  for (let ry = 0; ry < rows; ry++) {
    for (let rx = 0; rx < cols; rx++) {
      let hits = 0;
      for (let sy = 0; sy < superScale; sy++) {
        for (let sx = 0; sx < superScale; sx++) {
          if (fineMask[(ry * superScale + sy) * w + (rx * superScale + sx)]) hits++;
        }
      }
      result[ry * cols + rx] = hits / (superScale * superScale) >= 0.42 ? 1 : 0;
    }
  }
  return result;
}

export function sampleBuiltInShapeToModuleMask(shapeId, cols, rows, invert = false) {
  const shape = getBuiltInShape(shapeId);
  const superScale = 8;
  const w = cols * superScale;
  const h = rows * superScale;

  if (typeof document !== 'undefined' && typeof Path2D !== 'undefined') {
    const canvas = document.createElement('canvas');
    canvas.width = w;
    canvas.height = h;
    const ctx = canvas.getContext('2d', { willReadFrequently: true });
    ctx.scale(w / 100, h / 100);
    ctx.fillStyle = '#FFFFFF';
    const path = new Path2D(shape.path);
    ctx.fill(path, shape.evenOdd ? 'evenodd' : 'nonzero');
    const rgba = ctx.getImageData(0, 0, w, h).data;

    const result = new Uint8Array(cols * rows);
    for (let ry = 0; ry < rows; ry++) {
      for (let rx = 0; rx < cols; rx++) {
        let sum = 0;
        for (let sy = 0; sy < superScale; sy++) {
          for (let sx = 0; sx < superScale; sx++) {
            sum += rgba[((ry * superScale + sy) * w + (rx * superScale + sx)) * 4 + 3];
          }
        }
        const coverage = sum / (superScale * superScale * 255);
        const isDark = coverage >= 0.38;
        result[ry * cols + rx] = (invert ? !isDark : isDark) ? 1 : 0;
      }
    }
    return result;
  }

  // Analytical fallback for headless/Node environments (heart equation)
  const result = new Uint8Array(cols * rows);
  for (let ry = 0; ry < rows; ry++) {
    for (let rx = 0; rx < cols; rx++) {
      const nx = ((rx + 0.5) / cols) * 2.4 - 1.2;
      const ny = -(((ry + 0.5) / rows) * 2.4 - 1.15);
      const v = Math.pow(nx * nx + ny * ny - 1, 3) - nx * nx * ny * ny * ny;
      const isDark = v <= 0;
      result[ry * cols + rx] = (invert ? !isDark : isDark) ? 1 : 0;
    }
  }
  return result;
}

// MARK: - Layout & SVG Rendering

export function computeLayout(matrix, style) {
  const quiet = Math.max(0, style.quietZone);
  const totalModules = matrix.size + quiet * 2;
  const unit = 10;
  const qrSpan = totalModules * unit;
  const caption = (style.frameCaption || '').trim();
  const hasCaption = caption.length > 0;

  if (style.frameStyle === 'card') {
    const pad = Math.max(20, qrSpan * 0.05);
    const banner = hasCaption ? Math.max(44, qrSpan * 0.14) : 0;
    return {
      totalModules,
      qrOriginX: pad + quiet * unit,
      qrOriginY: pad + quiet * unit,
      canvasWidth: qrSpan + pad * 2,
      canvasHeight: qrSpan + pad * 2 + banner,
      cardPadding: pad,
      bannerHeight: banner,
      cornerRadius: Math.max(18, qrSpan * 0.06),
    };
  }

  if (style.frameStyle === 'banner') {
    const pad = Math.max(18, qrSpan * 0.045);
    const banner = Math.max(54, qrSpan * 0.16);
    return {
      totalModules,
      qrOriginX: pad + quiet * unit,
      qrOriginY: pad + quiet * unit,
      canvasWidth: qrSpan + pad * 2,
      canvasHeight: qrSpan + pad * 2 + banner,
      cardPadding: pad,
      bannerHeight: banner,
      cornerRadius: Math.max(20, qrSpan * 0.065),
    };
  }

  return {
    totalModules,
    qrOriginX: quiet * unit,
    qrOriginY: quiet * unit,
    canvasWidth: qrSpan,
    canvasHeight: qrSpan,
    cardPadding: 0,
    bannerHeight: 0,
    cornerRadius: 0,
  };
}

function fmt(value) {
  const rounded = Math.round(value * 100) / 100;
  return Number.isInteger(rounded) ? String(rounded) : String(rounded);
}

function escapeXML(value) {
  return String(value)
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&apos;');
}

function rectPath(x, y, w, h) {
  return `M${fmt(x)} ${fmt(y)}h${fmt(w)}v${fmt(h)}h${fmt(-w)}z`;
}

function circlePath(cx, cy, r) {
  return `M${fmt(cx - r)} ${fmt(cy)}a${fmt(r)} ${fmt(r)} 0 1 0 ${fmt(r * 2)} 0a${fmt(r)} ${fmt(r)} 0 1 0 ${fmt(-r * 2)} 0z`;
}

function roundedRectPath(x, y, w, h, tl, tr, br, bl) {
  const maxR = Math.min(w, h) * 0.5;
  const rTL = Math.min(tl, maxR);
  const rTR = Math.min(tr, maxR);
  const rBR = Math.min(br, maxR);
  const rBL = Math.min(bl, maxR);

  let p = `M${fmt(x + rTL)} ${fmt(y)}`;
  p += `H${fmt(x + w - rTR)}`;
  if (rTR > 0) p += `A${fmt(rTR)} ${fmt(rTR)} 0 0 1 ${fmt(x + w)} ${fmt(y + rTR)}`;
  p += `V${fmt(y + h - rBR)}`;
  if (rBR > 0) p += `A${fmt(rBR)} ${fmt(rBR)} 0 0 1 ${fmt(x + w - rBR)} ${fmt(y + h)}`;
  p += `H${fmt(x + rBL)}`;
  if (rBL > 0) p += `A${fmt(rBL)} ${fmt(rBL)} 0 0 1 ${fmt(x)} ${fmt(y + h - rBL)}`;
  p += `V${fmt(y + rTL)}`;
  if (rTL > 0) p += `A${fmt(rTL)} ${fmt(rTL)} 0 0 1 ${fmt(x + rTL)} ${fmt(y)}`;
  p += 'Z';
  return p;
}

function finderEyeSVGPath(x, y, unit, eyeStyle) {
  const outer = 7 * unit;
  const inner = 5 * unit;
  const pupil = 3 * unit;

  if (eyeStyle === 'square') {
    return (
      rectPath(x, y, outer, outer) +
      rectPath(x + unit, y + unit, inner, inner) +
      rectPath(x + 2 * unit, y + 2 * unit, pupil, pupil)
    );
  }
  if (eyeStyle === 'circle') {
    const cx = x + 3.5 * unit;
    const cy = y + 3.5 * unit;
    return circlePath(cx, cy, 3.5 * unit) + circlePath(cx, cy, 2.5 * unit) + circlePath(cx, cy, 1.5 * unit);
  }
  if (eyeStyle === 'leaf') {
    return (
      roundedRectPath(x, y, outer, outer, 2.6 * unit, 2.6 * unit, 0.5 * unit, 2.6 * unit) +
      roundedRectPath(x + unit, y + unit, inner, inner, 1.7 * unit, 1.7 * unit, 0.3 * unit, 1.7 * unit) +
      roundedRectPath(x + 2 * unit, y + 2 * unit, pupil, pupil, 1.1 * unit, 1.1 * unit, 0.25 * unit, 1.1 * unit)
    );
  }
  return (
    roundedRectPath(x, y, outer, outer, 2.0 * unit, 2.0 * unit, 2.0 * unit, 2.0 * unit) +
    roundedRectPath(x + unit, y + unit, inner, inner, 1.2 * unit, 1.2 * unit, 1.2 * unit, 1.2 * unit) +
    roundedRectPath(x + 2 * unit, y + 2 * unit, pupil, pupil, 0.85 * unit, 0.85 * unit, 0.85 * unit, 0.85 * unit)
  );
}

function isRenderedDark(matrix, x, y, plateCutout, bakedOverlay) {
  if (x < 0 || x >= matrix.size || y < 0 || y >= matrix.size) return false;
  const role = matrix.role(x, y);
  if (role === ModuleRole.FINDER || role === ModuleRole.SEPARATOR) return false;
  if (bakedOverlay) {
    const idx = y * matrix.size + x;
    if (bakedOverlay.bakedDark.has(idx)) return true;
    if (bakedOverlay.cleared.has(idx)) return false;
    return matrix.isDark(x, y);
  }
  if (
    plateCutout &&
    x >= plateCutout.minX &&
    x <= plateCutout.maxX &&
    y >= plateCutout.minY &&
    y <= plateCutout.maxY
  ) {
    return false;
  }
  return matrix.isDark(x, y);
}

export function bakedOverlayForStyle(matrix, style, { badgeImageElement = null } = {}) {
  if (!isBakedIntoModules(style)) return null;
  const cutout = centerCutout(
    matrix.size,
    effectiveBadgeFraction(style),
    effectiveBadgeAspectRatio(style)
  );
  if (!cutout) return null;

  let mask = null;
  if (style.badgeKind === 'shape') {
    mask = sampleBuiltInShapeToModuleMask(
      style.badgeBuiltInShape || 'heart',
      cutout.width,
      cutout.height,
      Boolean(style.badgeInvert)
    );
  } else if (style.badgeKind === 'image' && badgeImageElement) {
    mask = sampleImageToModuleMask(
      badgeImageElement,
      cutout.width,
      cutout.height,
      style.badgeThreshold ?? 0.5,
      Boolean(style.badgeInvert)
    );
  }
  return mask ? buildBakedOverlayFromMask(matrix, cutout, mask) : null;
}

export function renderSVG(matrix, style, pixelSize = 1024, { badgeImageElement = null } = {}) {
  const metrics = computeLayout(matrix, style);
  const unit = 10;

  let bakedOverlay = null;
  let plateCutout = null;
  const cutout = centerCutout(
    matrix.size,
    effectiveBadgeFraction(style),
    effectiveBadgeAspectRatio(style)
  );

  if (cutout) {
    if (isBakedIntoModules(style)) {
      bakedOverlay = bakedOverlayForStyle(matrix, style, { badgeImageElement });
    } else {
      plateCutout = cutout;
    }
  }

  const scaleFactor = pixelSize / metrics.canvasWidth;
  const outW = pixelSize;
  const outH = Math.round(metrics.canvasHeight * scaleFactor);

  let svg = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${fmt(metrics.canvasWidth)} ${fmt(metrics.canvasHeight)}" width="${outW}" height="${outH}" role="img" aria-label="QR Code">`;

  let defs = '';
  if (style.useGradient) {
    const coords =
      style.gradientDirection === 'vertical'
        ? ['0%', '0%', '0%', '100%']
        : style.gradientDirection === 'horizontal'
          ? ['0%', '0%', '100%', '0%']
          : ['0%', '0%', '100%', '100%'];
    defs += `<linearGradient id="qr-fg" x1="${coords[0]}" y1="${coords[1]}" x2="${coords[2]}" y2="${coords[3]}"><stop offset="0%" stop-color="${style.foregroundColor}"/><stop offset="100%" stop-color="${style.gradientEndColor}"/></linearGradient>`;
  }

  let badgeBox = null;
  if (hasActiveBadge(style) && !bakedOverlay && plateCutout) {
    badgeBox = {
      x: metrics.qrOriginX + plateCutout.minX * unit,
      y: metrics.qrOriginY + plateCutout.minY * unit,
      width: plateCutout.width * unit,
      height: plateCutout.height * unit,
    };
    if (style.badgeKind === 'image') {
      const minSide = Math.min(badgeBox.width, badgeBox.height);
      const inset = minSide * 0.11;
      const imgW = badgeBox.width - inset * 2;
      const imgH = badgeBox.height - inset * 2;
      if (style.badgeShape === 'circle') {
        const r = Math.min(imgW, imgH) * 0.5;
        defs += `<clipPath id="badge-clip"><circle cx="${fmt(badgeBox.x + badgeBox.width / 2)}" cy="${fmt(badgeBox.y + badgeBox.height / 2)}" r="${fmt(r)}"/></clipPath>`;
      } else {
        defs += `<clipPath id="badge-clip"><rect x="${fmt(badgeBox.x + inset)}" y="${fmt(badgeBox.y + inset)}" width="${fmt(imgW)}" height="${fmt(imgH)}" rx="${fmt(Math.min(imgW, imgH) * 0.14)}"/></clipPath>`;
      }
    }
  }

  if (defs) {
    svg += `\n  <defs>${defs}</defs>`;
  }

  const fgFill = style.useGradient ? 'url(#qr-fg)' : style.foregroundColor;
  const eyeFill = style.useCustomEyeColor ? style.eyeColor : fgFill;

  if (style.frameStyle === 'none') {
    if (!style.transparentBackground) {
      svg += `\n  <rect width="${fmt(metrics.canvasWidth)}" height="${fmt(metrics.canvasHeight)}" fill="${style.backgroundColor}"/>`;
    }
  } else {
    svg += `\n  <rect x="1.5" y="1.5" width="${fmt(metrics.canvasWidth - 3)}" height="${fmt(metrics.canvasHeight - 3)}" rx="${fmt(metrics.cornerRadius)}" fill="${style.backgroundColor}" stroke="${style.foregroundColor}" stroke-opacity="0.18" stroke-width="3"/>`;
    if (style.frameStyle === 'banner') {
      const pillPadX = metrics.cardPadding;
      const pillY = metrics.canvasHeight - metrics.bannerHeight;
      const pillW = metrics.canvasWidth - pillPadX * 2;
      const pillH = metrics.bannerHeight - metrics.cardPadding * 0.7;
      svg += `\n  <rect x="${fmt(pillPadX)}" y="${fmt(pillY)}" width="${fmt(pillW)}" height="${fmt(pillH)}" rx="${fmt(pillH * 0.38)}" fill="${fgFill}"/>`;
    }
  }

  let modulePaths = '';
  for (let y = 0; y < matrix.size; y++) {
    for (let x = 0; x < matrix.size; x++) {
      if (!isRenderedDark(matrix, x, y, plateCutout, bakedOverlay)) continue;

      const px = metrics.qrOriginX + x * unit;
      const py = metrics.qrOriginY + y * unit;

      switch (style.moduleStyle) {
        case 'square':
          modulePaths += `M${fmt(px - 0.04)} ${fmt(py - 0.04)}h${fmt(unit + 0.08)}v${fmt(unit + 0.08)}h${fmt(-(unit + 0.08))}z`;
          break;
        case 'rounded':
          modulePaths += roundedRectPath(px + 0.5, py + 0.5, unit - 1, unit - 1, 2.8, 2.8, 2.8, 2.8);
          break;
        case 'dots':
          modulePaths += circlePath(px + unit * 0.5, py + unit * 0.5, unit * 0.43);
          break;
        case 'connected': {
          const top = isRenderedDark(matrix, x, y - 1, plateCutout, bakedOverlay);
          const right = isRenderedDark(matrix, x + 1, y, plateCutout, bakedOverlay);
          const bottom = isRenderedDark(matrix, x, y + 1, plateCutout, bakedOverlay);
          const left = isRenderedDark(matrix, x - 1, y, plateCutout, bakedOverlay);
          const r = unit * 0.44;
          modulePaths += roundedRectPath(
            px - 0.04,
            py - 0.04,
            unit + 0.08,
            unit + 0.08,
            !top && !left ? r : 0,
            !top && !right ? r : 0,
            !bottom && !right ? r : 0,
            !bottom && !left ? r : 0
          );
          break;
        }
        case 'diamond': {
          const cx = px + unit * 0.5;
          const cy = py + unit * 0.5;
          const half = unit * 0.48;
          modulePaths += `M${fmt(cx)} ${fmt(cy - half)}L${fmt(cx + half)} ${fmt(cy)}L${fmt(cx)} ${fmt(cy + half)}L${fmt(cx - half)} ${fmt(cy)}z`;
          break;
        }
        case 'classy':
          modulePaths += roundedRectPath(px + 0.3, py + 0.3, unit - 0.6, unit - 0.6, 4.2, 0.8, 4.2, 0.8);
          break;
      }
    }
  }

  if (modulePaths) {
    svg += `\n  <path d="${modulePaths}" fill="${fgFill}"/>`;
  }

  let eyePaths = '';
  for (const origin of matrix.finderOrigins) {
    eyePaths += finderEyeSVGPath(
      metrics.qrOriginX + origin.x * unit,
      metrics.qrOriginY + origin.y * unit,
      unit,
      style.eyeStyle
    );
  }
  svg += `\n  <path d="${eyePaths}" fill="${eyeFill}" fill-rule="evenodd"/>`;

  if (badgeBox) {
    const minSide = Math.min(badgeBox.width, badgeBox.height);
    const isInvertedPlate = Boolean(style.badgeInvert) && style.badgeKind === 'shape';
    const plateFill = isInvertedPlate ? fgFill : style.backgroundColor;

    if (style.badgeShape === 'circle') {
      svg += `\n  <circle cx="${fmt(badgeBox.x + badgeBox.width / 2)}" cy="${fmt(badgeBox.y + badgeBox.height / 2)}" r="${fmt(minSide / 2)}" fill="${plateFill}"/>`;
    } else {
      svg += `\n  <rect x="${fmt(badgeBox.x)}" y="${fmt(badgeBox.y)}" width="${fmt(badgeBox.width)}" height="${fmt(badgeBox.height)}" rx="${fmt(minSide * 0.22)}" fill="${plateFill}"/>`;
    }

    if (style.badgeKind === 'shape') {
      const shape = getBuiltInShape(style.badgeBuiltInShape || 'heart');
      const inset = minSide * 0.14;
      const side = Math.min(badgeBox.width - inset * 2, badgeBox.height - inset * 2);
      const tx = badgeBox.x + (badgeBox.width - side) / 2;
      const ty = badgeBox.y + (badgeBox.height - side) / 2;
      const scale = side / 100;
      const shapeFill = isInvertedPlate ? style.backgroundColor : fgFill;
      const ruleAttr = shape.evenOdd ? ' fill-rule="evenodd"' : '';
      svg += `\n  <g transform="translate(${fmt(tx)} ${fmt(ty)}) scale(${fmt(scale)})"><path d="${shape.path}" fill="${shapeFill}"${ruleAttr}/></g>`;
    } else if (style.badgeKind === 'text') {
      const label = (style.badgeText || '').trim();
      const fontSize = minSide * (label.length <= 2 ? 0.56 : 0.36);
      svg += `\n  <text x="${fmt(badgeBox.x + badgeBox.width / 2)}" y="${fmt(badgeBox.y + badgeBox.height / 2)}" text-anchor="middle" dominant-baseline="central" font-family="-apple-system, BlinkMacSystemFont, 'SF Pro Rounded', system-ui, sans-serif" font-weight="700" font-size="${fmt(fontSize)}" fill="${style.foregroundColor}">${escapeXML(label)}</text>`;
    } else if (style.badgeKind === 'image' && style.badgeImageDataUrl) {
      let href = style.badgeImageDataUrl;
      if (style.badgeRenderStyle === 'twoTone' && badgeImageElement) {
        const tinted = makeTwoToneDataUrl(
          badgeImageElement,
          style.foregroundColor,
          style.badgeThreshold ?? 0.5,
          Boolean(style.badgeInvert)
        );
        if (tinted) href = tinted;
      }
      const inset = minSide * 0.11;
      const imgW = badgeBox.width - inset * 2;
      const imgH = badgeBox.height - inset * 2;
      // Preserve exact aspect ratio (`meet`) with zero distortion or cropping!
      svg += `\n  <image href="${escapeXML(href)}" x="${fmt(badgeBox.x + inset)}" y="${fmt(badgeBox.y + inset)}" width="${fmt(imgW)}" height="${fmt(imgH)}" preserveAspectRatio="xMidYMid meet" clip-path="url(#badge-clip)"/>`;
    }
  }

  const caption = (style.frameCaption || '').trim();
  if (style.frameStyle !== 'none' && caption) {
    const textColor = style.frameStyle === 'banner' ? style.backgroundColor : style.foregroundColor;
    let textY;
    let fontSize;
    if (style.frameStyle === 'banner') {
      const pillY = metrics.canvasHeight - metrics.bannerHeight;
      const pillH = metrics.bannerHeight - metrics.cardPadding * 0.7;
      textY = pillY + pillH * 0.52;
      fontSize = pillH * 0.44;
    } else {
      textY = metrics.canvasHeight - metrics.cardPadding - metrics.bannerHeight * 0.42;
      fontSize = metrics.bannerHeight * 0.42;
    }
    svg += `\n  <text x="${fmt(metrics.canvasWidth / 2)}" y="${fmt(textY)}" text-anchor="middle" dominant-baseline="central" font-family="-apple-system, BlinkMacSystemFont, 'SF Pro Rounded', system-ui, sans-serif" font-weight="700" letter-spacing="${fmt(fontSize * 0.08)}" font-size="${fmt(fontSize)}" fill="${textColor}">${escapeXML(caption)}</text>`;
  }

  svg += '\n</svg>\n';
  return svg;
}

export async function renderPNGBlob(matrix, style, pixelSize = 1024, options = {}) {
  const svgString = renderSVG(matrix, style, pixelSize, options);
  const metrics = computeLayout(matrix, style);
  const outW = pixelSize;
  const outH = Math.round(pixelSize * (metrics.canvasHeight / metrics.canvasWidth));

  const svgBlob = new Blob([svgString], { type: 'image/svg+xml;charset=utf-8' });
  const url = URL.createObjectURL(svgBlob);

  try {
    const img = await new Promise((resolve, reject) => {
      const el = new Image();
      el.onload = () => resolve(el);
      el.onerror = () => reject(new Error('Could not rasterize QR SVG.'));
      el.src = url;
    });

    const canvas = document.createElement('canvas');
    canvas.width = outW;
    canvas.height = outH;
    const ctx = canvas.getContext('2d');
    ctx.drawImage(img, 0, 0, outW, outH);

    return await new Promise((resolve, reject) => {
      canvas.toBlob((blob) => {
        if (blob) resolve(blob);
        else reject(new Error('Could not encode PNG blob.'));
      }, 'image/png');
    });
  } finally {
    URL.revokeObjectURL(url);
  }
}
