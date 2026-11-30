import assert from 'node:assert/strict';
import test from 'node:test';
import { encodeQR, centerCutoutRange } from '../docs/qr-engine.js';
import { buildPayload, suggestedFileStem } from '../docs/qr-payload.js';
import {
  STYLE_PRESETS,
  analyzeScannability,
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
