// Vector SVG renderer, contrast analytics, presets, and PNG rasterizer.
// 1:1 mirror of VibeQR/Engine/QRStyle.swift & QRSVGRenderer.swift.

import { ModuleRole, centerCutoutRange } from './qr-engine.js';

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
  const full = cleaned.length === 3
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
  if (style.badgeKind === 'text') return Boolean((style.badgeText || '').trim());
  if (style.badgeKind === 'image') return Boolean(style.badgeImageDataUrl);
  return false;
}

export function effectiveErrorCorrection(style) {
  return hasActiveBadge(style) ? 'H' : style.errorCorrection;
}

export function effectiveBadgeFraction(style) {
  return hasActiveBadge(style) ? Math.min(Math.max(style.badgeScale, 0.12), 0.26) : 0;
}

export function analyzeScannability(style) {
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
  if (hasActiveBadge(style) && style.badgeScale > 0.24) {
    warnings.push('Large center badges reduce error-correction headroom.');
  }

  return { minContrast, isInverted, warnings };
}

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
  // rounded
  return (
    roundedRectPath(x, y, outer, outer, 2.0 * unit, 2.0 * unit, 2.0 * unit, 2.0 * unit) +
    roundedRectPath(x + unit, y + unit, inner, inner, 1.2 * unit, 1.2 * unit, 1.2 * unit, 1.2 * unit) +
    roundedRectPath(x + 2 * unit, y + 2 * unit, pupil, pupil, 0.85 * unit, 0.85 * unit, 0.85 * unit, 0.85 * unit)
  );
}

function isConnectedNeighbor(matrix, x, y, cutout) {
  if (!matrix.isDark(x, y)) return false;
  const role = matrix.role(x, y);
  if (role === ModuleRole.FINDER || role === ModuleRole.SEPARATOR) return false;
  if (cutout && x >= cutout.min && x <= cutout.max && y >= cutout.min && y <= cutout.max) return false;
  return true;
}

export function renderSVG(matrix, style, pixelSize = 1024) {
  const metrics = computeLayout(matrix, style);
  const unit = 10;
  const cutout = centerCutoutRange(matrix.size, effectiveBadgeFraction(style));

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

  let badgeRect = null;
  if (hasActiveBadge(style) && cutout) {
    const span = cutout.max - cutout.min + 1;
    badgeRect = {
      x: metrics.qrOriginX + cutout.min * unit,
      y: metrics.qrOriginY + cutout.min * unit,
      size: span * unit,
    };
    if (style.badgeKind === 'image') {
      const inset = badgeRect.size * 0.12;
      const imgSize = badgeRect.size - inset * 2;
      if (style.badgeShape === 'circle') {
        defs += `<clipPath id="badge-clip"><circle cx="${fmt(badgeRect.x + badgeRect.size / 2)}" cy="${fmt(badgeRect.y + badgeRect.size / 2)}" r="${fmt(imgSize / 2)}"/></clipPath>`;
      } else {
        defs += `<clipPath id="badge-clip"><rect x="${fmt(badgeRect.x + inset)}" y="${fmt(badgeRect.y + inset)}" width="${fmt(imgSize)}" height="${fmt(imgSize)}" rx="${fmt(imgSize * 0.18)}"/></clipPath>`;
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
      if (!matrix.isDark(x, y)) continue;
      const role = matrix.role(x, y);
      if (role === ModuleRole.FINDER || role === ModuleRole.SEPARATOR) continue;
      if (cutout && x >= cutout.min && x <= cutout.max && y >= cutout.min && y <= cutout.max) continue;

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
          const top = isConnectedNeighbor(matrix, x, y - 1, cutout);
          const right = isConnectedNeighbor(matrix, x + 1, y, cutout);
          const bottom = isConnectedNeighbor(matrix, x, y + 1, cutout);
          const left = isConnectedNeighbor(matrix, x - 1, y, cutout);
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

  if (badgeRect) {
    if (style.badgeShape === 'circle') {
      svg += `\n  <circle cx="${fmt(badgeRect.x + badgeRect.size / 2)}" cy="${fmt(badgeRect.y + badgeRect.size / 2)}" r="${fmt(badgeRect.size / 2)}" fill="${style.backgroundColor}"/>`;
    } else {
      svg += `\n  <rect x="${fmt(badgeRect.x)}" y="${fmt(badgeRect.y)}" width="${fmt(badgeRect.size)}" height="${fmt(badgeRect.size)}" rx="${fmt(badgeRect.size * 0.22)}" fill="${style.backgroundColor}"/>`;
    }

    if (style.badgeKind === 'text') {
      const label = (style.badgeText || '').trim();
      const fontSize = badgeRect.size * (label.length <= 2 ? 0.56 : 0.36);
      svg += `\n  <text x="${fmt(badgeRect.x + badgeRect.size / 2)}" y="${fmt(badgeRect.y + badgeRect.size / 2)}" text-anchor="middle" dominant-baseline="central" font-family="-apple-system, BlinkMacSystemFont, 'SF Pro Rounded', system-ui, sans-serif" font-weight="700" font-size="${fmt(fontSize)}" fill="${style.foregroundColor}">${escapeXML(label)}</text>`;
    } else if (style.badgeKind === 'image' && style.badgeImageDataUrl) {
      const inset = badgeRect.size * 0.12;
      const imgSize = badgeRect.size - inset * 2;
      svg += `\n  <image href="${escapeXML(style.badgeImageDataUrl)}" x="${fmt(badgeRect.x + inset)}" y="${fmt(badgeRect.y + inset)}" width="${fmt(imgSize)}" height="${fmt(imgSize)}" preserveAspectRatio="xMidYMid slice" clip-path="url(#badge-clip)"/>`;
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

export async function renderPNGBlob(matrix, style, pixelSize = 1024) {
  const svgString = renderSVG(matrix, style, pixelSize);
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
