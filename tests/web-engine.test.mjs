import assert from 'node:assert/strict';
import test from 'node:test';
import { encodeQR, centerCutout, centerCutoutRange } from '../docs/qr-engine.js';
import { buildPayload, suggestedFileStem } from '../docs/qr-payload.js';
import {
  BUILT_IN_SHAPES,
  STYLE_PRESETS,
  analyzeScannability,
  classifyInkMask,
  contrastRatio,
  renderSVG,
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
