import assert from 'node:assert/strict';
import test from 'node:test';
import {
  encodeForBakedLogo,
  encodeQR,
  evaluateReedSolomonBudget,
  ModuleRole,
  centerCutout,
  centerCutoutRange,
} from '../docs/qr-engine.js';
import { buildPayload, suggestedFileStem } from '../docs/qr-payload.js';
import {
  BUILT_IN_SHAPES,
  STYLE_PRESETS,
  analyzeScannability,
  bakedOverlayForStyle,
  buildBakedOverlayFromMask,
  classifyInkMask,
  contrastRatio,
  renderSVG,
  sampleBuiltInShapeToModuleMask,
} from '../docs/qr-renderer.js';

test('selects optimal QR encoding modes and versions', () => {
  const num = encodeQR('01234567890123456789', 'M');
  assert.equal(num.mode, 'numeric');
  assert.equal(num.version, 1);
  assert.equal(num.size, 21);

  const alpha = encodeQR('HTTPS://VIBEQR.DEV/HELLO', 'M');
  assert.equal(alpha.mode, 'alphanumeric');

  const utf8 = encodeQR('https://github.com/carbocation/vibeqr ✨', 'M');
  assert.equal(utf8.mode, 'byte');
});

test('rejects empty and oversized payloads', () => {
  assert.throws(() => encodeQR('', 'M'));
  assert.throws(() => encodeQR('A'.repeat(5000), 'H'));
});

test('handles version 7+ version bits and multi-block interleaving', () => {
  const v7 = encodeQR('VibeQR-OpenSource-MIT-'.repeat(10), 'M');
  assert.ok(v7.version >= 7);
  assert.equal(v7.size, v7.version * 4 + 17);

  const v10 = encodeQR('0123456789abcdef'.repeat(22), 'H');
  assert.ok(v10.version >= 10);
});

test('formats Wi-Fi, vCard, Email, and SMS payloads with proper escaping', () => {
  assert.equal(
    buildPayload({
      kind: 'wifi',
      wifiSSID: 'Café;Home:5G',
      wifiPassword: 'p@ss\\word,"1"',
      wifiEncryption: 'WPA',
      wifiHidden: true,
    }),
    'WIFI:T:WPA;S:Café\\;Home\\:5G;P:p@ss\\\\word\\,\\"1\\";H:true;;'
  );

  const vcard = buildPayload({
    kind: 'contact',
    contactFirstName: 'Ada',
    contactLastName: 'Lovelace',
    contactOrganization: 'Babbage, Ltd.',
    contactPhone: '+1-555-0100',
    contactEmail: 'ada@example.org',
  });
  assert.ok(vcard.startsWith('BEGIN:VCARD\nVERSION:3.0\n'));
  assert.ok(vcard.includes('N:Lovelace;Ada;;;'));
  assert.ok(vcard.includes('ORG:Babbage\\, Ltd.'));
  assert.ok(vcard.endsWith('\nEND:VCARD'));

  assert.equal(
    buildPayload({
      kind: 'email',
      emailAddress: 'hi@example.org',
      emailSubject: 'Hello & Welcome',
      emailBody: 'Line 1',
    }),
    'mailto:hi@example.org?subject=Hello%20%26%20Welcome&body=Line%201'
  );

  assert.equal(
    buildPayload({
      kind: 'phoneOrSMS',
      phoneMode: 'sms',
      phoneNumber: '+15550199',
      smsBody: 'On my way!',
    }),
    'SMSTO:+15550199:On my way!'
  );

  assert.equal(
    suggestedFileStem({ kind: 'textOrURL', text: 'https://www.github.com/carbocation/vibeqr' }),
    'github-com'
  );
});

test('computes contrast, scannability warnings, and crisp SVG output', () => {
  assert.ok(Math.abs(contrastRatio('#000000', '#FFFFFF') - 21) < 0.05);

  const lowContrast = analyzeScannability({
    foregroundColor: '#CCCCCC',
    backgroundColor: '#FFFFFF',
    useGradient: false,
    useCustomEyeColor: false,
    transparentBackground: false,
    quietZone: 1,
    badgeKind: 'none',
    badgeScale: 0.2,
  });
  assert.ok(lowContrast.warnings.some((w) => w.includes('Low contrast')));
  assert.ok(lowContrast.warnings.some((w) => w.includes('Quiet zone')));

  const matrix = encodeQR('https://github.com/carbocation/vibeqr', 'H');
  assert.ok(centerCutoutRange(matrix.size, 0.2));

  for (const preset of STYLE_PRESETS) {
    const svg = renderSVG(
      matrix,
      {
        errorCorrection: 'H',
        gradientEndColor: '#2973D9',
        gradientDirection: 'diagonal',
        eyeColor: '#2973D9',
        quietZone: 4,
        frameStyle: 'banner',
        frameCaption: 'SCAN <NOW> & GO',
        badgeKind: 'text',
        badgeText: '✨',
        badgeShape: 'circle',
        badgeScale: 0.2,
        ...preset.patch,
      },
      1024
    );
    assert.ok(svg.startsWith('<svg '));
    assert.ok(svg.includes('SCAN &lt;NOW&gt; &amp; GO'));
    assert.ok(svg.includes('fill-rule="evenodd"'));
  }
});

test('preserves wide logo aspect ratios and renders two-tone & baked-in shapes', () => {
  const matrix = encodeQR('https://github.com/carbocation/vibeqr', 'H', { minVersion: 6 });
  const wide = centerCutout(matrix.size, 0.22, 3.0);
  const square = centerCutout(matrix.size, 0.22, 1.0);
  assert.ok(wide && square);
  assert.ok(wide.width > wide.height, 'Wide 3:1 cutout should be wider than tall');
  assert.equal(square.width, square.height, 'Square cutout should be symmetric');

  // Verify flat white-on-transparent PNG is still recognized as ink
  const rgba = new Uint8Array([
    255, 255, 255, 0,
    255, 255, 255, 255,
  ]);
  const mask = classifyInkMask(rgba, 2, 1, 0.5, false);
  assert.deepEqual(Array.from(mask), [0, 1]);

  // Verify built-in Heart and Heart ECG shapes render cleanly in both Two-Tone and Baked Dots modes
  for (const shape of BUILT_IN_SHAPES.slice(0, 2)) {
    for (const renderStyle of ['twoTone', 'bakedIn']) {
      const svg = renderSVG(
        matrix,
        {
          errorCorrection: 'H',
          moduleStyle: 'connected',
          eyeStyle: 'rounded',
          foregroundColor: '#141724',
          useGradient: false,
          gradientEndColor: '#2973D9',
          gradientDirection: 'diagonal',
          useCustomEyeColor: false,
          eyeColor: '#2973D9',
          backgroundColor: '#FFFFFF',
          transparentBackground: false,
          quietZone: 4,
          frameStyle: 'none',
          frameCaption: '',
          badgeKind: 'shape',
          badgeBuiltInShape: shape.id,
          badgeRenderStyle: renderStyle,
          badgeShape: 'roundedSquare',
          badgeScale: 0.23,
          badgeInvert: false,
        },
        1024
      );
      assert.ok(svg.startsWith('<svg '));
      assert.ok(!svg.includes('<image '), 'Shape SVG should stay 100% vector');
    }
  }

  // Verify uploaded image SVG uses preserveAspectRatio="xMidYMid meet" (never crops)
  const imgSvg = renderSVG(
    matrix,
    {
      errorCorrection: 'H',
      moduleStyle: 'square',
      eyeStyle: 'square',
      foregroundColor: '#000000',
      useGradient: false,
      gradientEndColor: '#000000',
      gradientDirection: 'diagonal',
      useCustomEyeColor: false,
      eyeColor: '#000000',
      backgroundColor: '#FFFFFF',
      transparentBackground: false,
      quietZone: 4,
      frameStyle: 'none',
      frameCaption: '',
      badgeKind: 'image',
      badgeRenderStyle: 'original',
      badgeShape: 'roundedSquare',
      badgeScale: 0.22,
      badgeImageDataUrl: 'data:image/png;base64,iVBORw0KGgo=',
      badgeImageAspectRatio: 3.0,
    },
    1024
  );
  assert.ok(imgSvg.includes('preserveAspectRatio="xMidYMid meet"'));
});

test('protects alignment modules in baked overlays while preserving logo contours and v6 clarity', () => {
  // Exact regression case: v7, EC H, centered 11x11 cutout, all-ones logo mask
  const matrix = encodeQR('https://github.com/carbocation/vibeqr', 'H', { minVersion: 7 });
  assert.equal(matrix.version, 7);
  assert.equal(matrix.size, 45);

  const center = Math.floor(matrix.size / 2);
  const cutout = {
    minX: center - 5,
    maxX: center + 5,
    minY: center - 5,
    maxY: center + 5,
    width: 11,
    height: 11,
  };
  const allOnes = new Uint8Array(cutout.width * cutout.height).fill(1);
  const overlay = buildBakedOverlayFromMask(matrix, cutout, allOnes);

  let alignmentInCutout = 0;
  let overwrittenAlignment = 0;
  let bakedDataInCutout = 0;

  for (let y = 0; y < matrix.size; y++) {
    for (let x = 0; x < matrix.size; x++) {
      const idx = y * matrix.size + x;
      const role = matrix.role(x, y);
      const inCutout = x >= cutout.minX && x <= cutout.maxX && y >= cutout.minY && y <= cutout.maxY;
      const effectiveDark = overlay.bakedDark.has(idx)
        ? true
        : overlay.cleared.has(idx)
          ? false
          : matrix.isDark(x, y);

      if (role === ModuleRole.ALIGNMENT) {
        if (inCutout) alignmentInCutout++;
        assert.equal(overlay.bakedDark.has(idx), false, `alignment (${x},${y}) must not be in bakedDark`);
        assert.equal(overlay.cleared.has(idx), false, `alignment (${x},${y}) must not be in cleared`);
        if (effectiveDark !== matrix.isDark(x, y)) overwrittenAlignment++;
      } else if (role === ModuleRole.DATA && inCutout) {
        assert.equal(overlay.bakedDark.has(idx), true, `data module (${x},${y}) in all-ones cutout should be baked dark`);
        bakedDataInCutout++;
      }
    }
  }

  assert.equal(alignmentInCutout, 25);
  assert.equal(overwrittenAlignment, 0);
  assert.equal(bakedDataInCutout, 11 * 11 - 25);
  // 1-module halo around the 11x11 perimeter is 13*4 - 4 = 48 data modules
  assert.equal(overlay.cleared.size, 48);

  // Halo around dark logo pixels overlapping a dark alignment edge stays intact,
  // while alignment modules themselves are never cleared even when adjacent logoMask is 0/1.
  const sparseMask = new Uint8Array(11 * 11);
  // (20, 24) is the bottom-left corner of v7's center alignment pattern (dark outer ring);
  // dx = 20 - 17 = 3, dy = 24 - 17 = 7
  sparseMask[7 * 11 + 3] = 1;
  const sparseOverlay = buildBakedOverlayFromMask(matrix, cutout, sparseMask);
  assert.equal(sparseOverlay.bakedDark.size, 0, 'dark alignment pixel itself stays protected');
  assert.equal(
    sparseOverlay.cleared.has(25 * matrix.size + 19),
    true,
    'non-protected neighbor of dark logo-coincident alignment pixel keeps 1-module halo'
  );
  assert.equal(
    sparseOverlay.cleared.has(24 * matrix.size + 20),
    false,
    'alignment pixel itself is never cleared'
  );

  // Version 2 at max baked scale (0.30): halo reaches (16, 16), corner of v2's sole alignment pattern at (18, 18)
  const v2 = encodeQR('A', 'H', { minVersion: 2 });
  assert.equal(v2.version, 2);
  const v2Cutout = centerCutout(v2.size, 0.30, 1.0);
  assert.ok(v2Cutout);
  const v2Ones = new Uint8Array(v2Cutout.width * v2Cutout.height).fill(1);
  const v2Overlay = buildBakedOverlayFromMask(v2, v2Cutout, v2Ones);
  assert.equal(v2.role(16, 16), ModuleRole.ALIGNMENT);
  assert.equal(v2Overlay.cleared.has(16 * v2.size + 16), false, 'v2 alignment corner must not be cleared by halo');

  // Version 6 (default effectiveMinVersion for baked logos) has no center alignment overlap
  const v6 = encodeQR('https://github.com/carbocation/vibeqr', 'H', { minVersion: 6 });
  assert.equal(v6.version, 6);
  const v6Cutout = centerCutout(v6.size, 0.23, 1.0);
  assert.ok(v6Cutout);
  const v6Ones = new Uint8Array(v6Cutout.width * v6Cutout.height).fill(1);
  const v6Overlay = buildBakedOverlayFromMask(v6, v6Cutout, v6Ones);
  assert.equal(
    v6Overlay.bakedDark.size,
    v6Cutout.width * v6Cutout.height,
    'v6 centered logo remains 100% uninterrupted by alignment patterns'
  );
});

test('evaluates Reed-Solomon budget and optimizes mask for larger baked-in logos', () => {
  const payload = 'https://github.com/carbocation/vibeqr';
  const style = {
    errorCorrection: 'H',
    foregroundColor: '#141724',
    backgroundColor: '#FFFFFF',
    useGradient: false,
    useCustomEyeColor: false,
    transparentBackground: false,
    quietZone: 4,
    badgeKind: 'shape',
    badgeBuiltInShape: 'heart',
    badgeRenderStyle: 'bakedIn',
    badgeScale: 0.5,
    badgeInvert: false,
  };

  // Without logo-aware mask optimization, a 50% (21x21) v6 heart exceeds RS-H on the default mask
  const defaultMatrix = encodeQR(payload, 'H', { minVersion: 6 });
  const defaultOverlay = bakedOverlayForStyle(defaultMatrix, style);
  const defaultBudget = evaluateReedSolomonBudget(defaultMatrix, defaultOverlay);
  assert.equal(defaultBudget.numBlocks, 4);
  assert.equal(defaultBudget.maxCorrectablePerBlock, 14);

  // With logo-aware mask optimization, the chosen mask fits within RS-H (<= 14/block)
  let optimizedOverlay = null;
  const optimizedMatrix = encodeQR(payload, 'H', {
    minVersion: 6,
    bakedOverlayForMatrix: (preview) => {
      optimizedOverlay = bakedOverlayForStyle(preview, style);
      return optimizedOverlay;
    },
  });
  const optimizedBudget = evaluateReedSolomonBudget(optimizedMatrix, optimizedOverlay);
  assert.ok(
    optimizedBudget.maxBlockErrors <= defaultBudget.maxBlockErrors,
    'logo-aware mask must not increase worst-block errors'
  );
  assert.ok(
    optimizedBudget.maxBlockErrors < defaultBudget.maxBlockErrors ||
      optimizedBudget.totalCorruptedCodewords <= defaultBudget.totalCorruptedCodewords
  );
  assert.equal(optimizedBudget.isDecodable, true, '50% v6 heart should become RS-decodable with mask optimization');

  // Verify exact RS-aware scannability warnings
  const overAnalysis = analyzeScannability(style, {
    ...optimizedBudget,
    maxBlockErrors: 15,
    utilization: 15 / 14,
    isDecodable: false,
  });
  assert.ok(overAnalysis.warnings.some((w) => w.includes('exceeds Reed-Solomon')));

  const comfortableAnalysis = analyzeScannability(style, {
    ...optimizedBudget,
    maxBlockErrors: 9,
    utilization: 9 / 14,
    isDecodable: true,
  });
  assert.equal(comfortableAnalysis.warnings.length, 0);

  // Also verify direct custom cutout mask optimization never degrades worst-block RS errors
  const cut = centerCutout(defaultMatrix.size, 0.45, 1.0);
  const heartMask = sampleBuiltInShapeToModuleMask('heart', cut.width, cut.height, false);
  const opt45 = encodeQR(payload, 'H', {
    minVersion: 6,
    bakedOverlayForMatrix: (preview) => buildBakedOverlayFromMask(preview, cut, heartMask),
  });
  const bud45 = evaluateReedSolomonBudget(opt45, buildBakedOverlayFromMask(opt45, cut, heartMask));
  assert.equal(bud45.isDecodable, true);
});

test('solves unused GF(2) padding bits to eliminate Reed-Solomon errors under baked logos', () => {
  // Short payload (< 13 bytes) leaves free padding bits in every RS block on v6 (datLen = 15/block)
  const shortPayload = 'vibe.qr';
  const style = {
    errorCorrection: 'H',
    badgeKind: 'shape',
    badgeBuiltInShape: 'heart',
    badgeRenderStyle: 'bakedIn',
    badgeScale: 0.5,
    badgeInvert: false,
  };

  let shortOverlay = null;
  const solvedShort = encodeQR(shortPayload, 'H', {
    minVersion: 6,
    bakedOverlayForMatrix: (preview) => {
      shortOverlay = bakedOverlayForStyle(preview, style);
      return shortOverlay;
    },
  });
  const shortBudget = evaluateReedSolomonBudget(solvedShort, shortOverlay);
  assert.equal(shortBudget.isDecodable, true);
  assert.equal(shortBudget.blockErrors[1], 0);
  assert.equal(shortBudget.blockErrors[2], 0);
  assert.equal(shortBudget.blockErrors[3], 0);
  assert.ok(
    shortBudget.maxBlockErrors <= 6,
    `expected GF(2) solver to keep 50% v6 heart <= 6 errors/block for short payload, got ${shortBudget.maxBlockErrors}`
  );
  assert.ok(shortBudget.totalCorruptedCodewords <= 6);

  // Standard 37-byte URL on v6: blocks 2 & 3 have free padding bytes, slashing total errors vs mask-only
  const stdUrl = 'https://github.com/carbocation/vibeqr';
  let stdOverlay = null;
  const solvedStd = encodeQR(stdUrl, 'H', {
    minVersion: 6,
    bakedOverlayForMatrix: (preview) => {
      stdOverlay = bakedOverlayForStyle(preview, style);
      return stdOverlay;
    },
  });
  const stdBudget = evaluateReedSolomonBudget(solvedStd, stdOverlay);
  assert.equal(stdBudget.isDecodable, true);
  assert.equal(stdBudget.blockErrors[3], 0, 'block 3 has 15 free padding bytes and should reach 0 RS errors');
  assert.ok(stdBudget.totalCorruptedCodewords <= 32);

  // Zero free padding bytes (payload fills v6 EC H capacity of 58 bytes): falls back cleanly
  const fullPayload = 'a'.repeat(58);
  let fullOverlay = null;
  const solvedFull = encodeQR(fullPayload, 'H', {
    minVersion: 6,
    bakedOverlayForMatrix: (preview) => {
      fullOverlay = bakedOverlayForStyle(preview, { ...style, badgeScale: 0.35 });
      return fullOverlay;
    },
  });
  const fullBudget = evaluateReedSolomonBudget(solvedFull, fullOverlay);
  assert.equal(solvedFull.version, 6);
  assert.equal(fullBudget.isDecodable, true);
});

test('auto-selects EC/version and relaxed bounds for 55–75% baked-in logos while protecting all function roles', () => {
  const payload = 'https://github.com/carbocation/vibeqr';

  // Relaxed baked cutout expands up to size - 14 (27x27 on v6) while default plate cutout stays at size - 18 (23x23)
  const v6Strict = centerCutout(41, 0.70, 1.0);
  const v6Relaxed = centerCutout(41, 0.70, 1.0, { allowFinderCorners: true });
  assert.equal(v6Strict.width, 23);
  assert.equal(v6Relaxed.width, 27);
  assert.equal(v6Relaxed.minX, 7);
  assert.equal(v6Relaxed.maxX, 33);

  // Even an all-ones mask on the relaxed 27x27 v6 cutout must never touch finder/separator/format/timing/alignment
  const v6 = encodeQR(payload, 'H', { minVersion: 6 });
  const v6AllOnes = new Uint8Array(v6Relaxed.width * v6Relaxed.height).fill(1);
  const v6Ov = buildBakedOverlayFromMask(v6, v6Relaxed, v6AllOnes);
  for (let y = 0; y < v6.size; y++) {
    for (let x = 0; x < v6.size; x++) {
      if (v6.role(x, y) !== ModuleRole.DATA) {
        const idx = y * v6.size + x;
        assert.equal(v6Ov.bakedDark.has(idx), false, `protected (${x},${y}) must not be in bakedDark`);
        assert.equal(v6Ov.cleared.has(idx), false, `protected (${x},${y}) must not be in cleared`);
      }
    }
  }

  // Moderate 30% logo stays on chunky v6 EC H
  const style30 = {
    errorCorrection: 'H',
    badgeKind: 'shape',
    badgeBuiltInShape: 'heart',
    badgeRenderStyle: 'bakedIn',
    badgeScale: 0.30,
    badgeInvert: false,
  };
  const res30 = encodeForBakedLogo(payload, (p) => bakedOverlayForStyle(p, style30), { minVersion: 6 });
  assert.equal(res30.matrix.version, 6);
  assert.equal(res30.matrix.errorCorrection, 'H');
  assert.equal(res30.rsBudget.isDecodable, true);

  // Large 65% and 75% baked Heart auto-step up to open-center v14 EC L with healthy RS headroom
  for (const scale of [0.65, 0.75]) {
    const bigStyle = { ...style30, badgeScale: scale };
    const res = encodeForBakedLogo(payload, (p) => bakedOverlayForStyle(p, bigStyle), { minVersion: 6 });
    assert.ok(res.matrix.version >= 14, `expected v14+ step-up at ${scale * 100}%`);
    assert.equal(res.rsBudget.isDecodable, true, `${scale * 100}% baked Heart must be RS-decodable`);
    assert.ok(
      res.rsBudget.maxCorrectablePerBlock - res.rsBudget.maxBlockErrors >= 4,
      `expected >= 4 spare codewords/block at ${scale * 100}%, got ${res.rsBudget.maxBlockErrors}/${res.rsBudget.maxCorrectablePerBlock}`
    );
  }
});
