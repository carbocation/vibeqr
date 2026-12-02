import { encodeForBakedLogo, encodeQR } from './qr-engine.js';
import { buildPayload, suggestedFileStem } from './qr-payload.js';
import {
  BUILT_IN_SHAPES,
  STYLE_PRESETS,
  analyzeScannability,
  bakedOverlayForStyle,
  effectiveErrorCorrection,
  effectiveMinVersion,
  hasActiveBadge,
  isBakedIntoModules,
  renderPNGBlob,
  renderSVG,
} from './qr-renderer.js';

const QUICK_EMOJIS = ['✨', '🚀', '📶', '☕️', '🎵', '❤️', '🌐', '📍'];

const state = {
  draft: {
    kind: 'textOrURL',
    text: 'https://github.com/carbocation/vibeqr',
    wifiSSID: '',
    wifiPassword: '',
    wifiEncryption: 'WPA',
    wifiHidden: false,
    contactFirstName: '',
    contactLastName: '',
    contactOrganization: '',
    contactTitle: '',
    contactPhone: '',
    contactEmail: '',
    contactWebsite: '',
    contactNote: '',
    emailAddress: '',
    emailSubject: '',
    emailBody: '',
    phoneMode: 'sms',
    phoneNumber: '',
    smsBody: '',
  },
  style: {
    errorCorrection: 'M',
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
    frameCaption: 'SCAN ME',
    badgeKind: 'none',
    badgeBuiltInShape: 'heart',
    badgeText: '✨',
    badgeShape: 'roundedSquare',
    badgeRenderStyle: 'twoTone',
    badgeThreshold: 0.5,
    badgeInvert: false,
    badgeScale: 0.21,
    badgeImageDataUrl: null,
    badgeImageName: null,
    badgeImageAspectRatio: 1.0,
  },
  badgeImageElement: null,
  exportSize: 1024,
  matrix: null,
  lastSVG: '',
  lastPayload: '',
};

const el = (id) => document.getElementById(id);

const barcodeDetector =
  typeof window !== 'undefined' && 'BarcodeDetector' in window
    ? new window.BarcodeDetector({ formats: ['qr_code'] })
    : null;

let verifySeq = 0;

function updateRangeProgress(input) {
  if (!CSS.supports('accent-color', 'auto')) {
    const min = Number(input.min || 0);
    const max = Number(input.max || 100);
    const pct = ((Number(input.value) - min) / Math.max(max - min, 1)) * 100;
    input.style.setProperty('--progress', `${pct}%`);
  }
}

function setExportEnabled(enabled) {
  el('download-png-btn').disabled = !enabled;
  el('download-svg-btn').disabled = !enabled;
  document.querySelectorAll('.copy-button').forEach((b) => {
    b.disabled = !enabled;
  });
}

function updateECLAndBadgeControls() {
  const locked = hasActiveBadge(state.style);
  const baked = isBakedIntoModules(state.style);
  const displayEcl = baked && state.matrix ? state.matrix.errorCorrection : locked ? 'H' : state.style.errorCorrection;
  el('ecl-group').querySelectorAll('.seg-btn').forEach((btn) => {
    btn.disabled = locked;
    btn.classList.toggle('active', btn.dataset.ecl === displayEcl);
  });
  el('ecl-hint').textContent = baked
    ? 'Automatically optimized (version, EC level, mask & GF(2) padding) for your baked logo size.'
    : locked
      ? 'Automatically set to High (30%) while a center badge is active.'
      : 'Higher levels survive damage or logos better at the cost of denser dots.';

  el('plate-shape-row').classList.toggle('hidden', baked);
  const scaleInput = el('badge-scale');
  scaleInput.max = baked ? '75' : '26';
  if (!baked && Number(scaleInput.value) > 26) {
    scaleInput.value = '26';
    state.style.badgeScale = 0.26;
    el('badge-scale-val').textContent = '26%';
  }
  updateRangeProgress(scaleInput);

  el('badge-geometry-hint').textContent = baked
    ? 'Bakes your two-tone logo into the QR module grid using auto-selected EC/version density, GF(2) padding solving, and live Reed-Solomon headroom checks.'
    : "Preserves your logo's aspect ratio within the same error-correction area budget and upgrades error correction to High (30%).";

  el('logo-style-controls').classList.toggle('hidden', !state.style.badgeImageDataUrl);
  el('logo-threshold-controls').classList.toggle(
    'hidden',
    state.style.badgeRenderStyle === 'original'
  );

  // Sync invert checkboxes across Shape and Logo panels
  el('shape-invert').checked = state.style.badgeInvert;
  el('logo-invert').checked = state.style.badgeInvert;
}

async function verifyScannability(matrix, payload, styleSnapshot, badgeImgSnapshot, seq, rsBudget = null) {
  const analysis = analyzeScannability(styleSnapshot, rsBudget);
  const badgeEl = el('scan-status');
  const contrastEl = el('contrast-meta');
  const warnEl = el('warning-line');

  contrastEl.textContent = styleSnapshot.transparentBackground
    ? 'Transparent bg'
    : `Contrast ${analysis.minContrast.toFixed(1)}:1`;

  if (analysis.warnings.length > 0) {
    warnEl.textContent = analysis.warnings[0];
    warnEl.classList.remove('hidden');
  } else {
    warnEl.textContent = '';
    warnEl.classList.add('hidden');
  }

  if (barcodeDetector) {
    badgeEl.textContent = 'Checking scan…';
    badgeEl.className = 'status-badge';
    try {
      const verifyStyle = { ...styleSnapshot, transparentBackground: false };
      const blob = await renderPNGBlob(matrix, verifyStyle, 512, {
        badgeImageElement: badgeImgSnapshot,
      });
      const bitmap = await createImageBitmap(blob);
      const detected = await barcodeDetector.detect(bitmap);
      bitmap.close();
      if (seq !== verifySeq) return;
      const values = detected.map((d) => d.rawValue);
      if (values.includes(payload)) {
        badgeEl.textContent = '✓ Verified scannable';
        badgeEl.className = 'status-badge';
      } else if (values.length > 0) {
        badgeEl.textContent = '⚠ Scan mismatch';
        badgeEl.className = 'status-badge error';
      } else {
        badgeEl.textContent = '✕ Not scannable';
        badgeEl.className = 'status-badge error';
      }
      return;
    } catch {
      if (seq !== verifySeq) return;
    }
  }

  if ((analysis.minContrast < 3.0 && !styleSnapshot.transparentBackground) || (rsBudget && !rsBudget.isDecodable)) {
    badgeEl.textContent = rsBudget && !rsBudget.isDecodable ? '⚠ Over RS limit' : '⚠ Low contrast';
    badgeEl.className = 'status-badge error';
  } else if (analysis.warnings.length > 0) {
    badgeEl.textContent = '⚠ Check warnings';
    badgeEl.className = 'status-badge warn';
  } else {
    badgeEl.textContent = '✓ Ready to scan';
    badgeEl.className = 'status-badge';
  }
}

function regenerate() {
  updateECLAndBadgeControls();
  const payload = buildPayload(state.draft);
  state.lastPayload = payload;
  el('byte-count').textContent = `${new TextEncoder().encode(payload).length} UTF-8 bytes`;

  const card = el('qr-stage-card');
  const empty = el('empty-state');
  const pill = el('status-pill');

  if (!payload) {
    state.matrix = null;
    state.lastSVG = '';
    el('qr-svg-source').value = '';
    card.classList.add('hidden');
    pill.classList.add('hidden');
    el('warning-line').classList.add('hidden');
    el('empty-title').textContent = 'Ready to generate';
    el('empty-message').textContent = 'Enter a link, Wi-Fi network, or contact details to generate your QR code.';
    empty.classList.remove('hidden');
    setExportEnabled(false);
    return;
  }

  try {
    const minVersion = effectiveMinVersion(state.style);
    let matrix;
    let rsBudget = null;
    if (isBakedIntoModules(state.style)) {
      const result = encodeForBakedLogo(
        payload,
        (previewMatrix) =>
          bakedOverlayForStyle(previewMatrix, state.style, {
            badgeImageElement: state.badgeImageElement,
          }),
        { minVersion }
      );
      matrix = result.matrix;
      rsBudget = result.rsBudget;
    } else {
      const ecl = effectiveErrorCorrection(state.style);
      matrix = encodeQR(payload, ecl, { minVersion });
    }
    state.matrix = matrix;
    updateECLAndBadgeControls();
    const svg = renderSVG(matrix, state.style, state.exportSize, {
      badgeImageElement: state.badgeImageElement,
    });
    state.lastSVG = svg;
    el('qr-svg-source').value = svg;
    el('qr-svg-host').innerHTML = svg;
    card.classList.toggle(
      'checkerboard',
      state.style.transparentBackground && state.style.frameStyle === 'none'
    );
    card.classList.remove('hidden');
    pill.classList.remove('hidden');
    empty.classList.add('hidden');
    const rsMeta = rsBudget ? ` · RS ${rsBudget.maxBlockErrors}/${rsBudget.maxCorrectablePerBlock}` : '';
    el('qr-meta').textContent = `v${matrix.version} · ${matrix.size}×${matrix.size} · EC ${matrix.errorCorrection}${rsMeta}`;
    setExportEnabled(true);

    verifySeq += 1;
    const seq = verifySeq;
    const snapshot = { ...state.style };
    verifyScannability(matrix, payload, snapshot, state.badgeImageElement, seq, rsBudget);
  } catch (err) {
    state.matrix = null;
    state.lastSVG = '';
    el('qr-svg-source').value = '';
    card.classList.add('hidden');
    pill.classList.add('hidden');
    el('warning-line').classList.add('hidden');
    el('empty-title').textContent = 'Cannot encode payload';
    el('empty-message').textContent = err.message;
    empty.classList.remove('hidden');
    setExportEnabled(false);
  }
}

// Copy feedback following modern-web-guidance `copy-button`
const copyTimers = new WeakMap();
let lastAnnouncement = '';

function reportCopy(button, ok, label) {
  const tip = button.nextElementSibling;
  clearTimeout(copyTimers.get(button));
  button.removeAttribute('data-copied');
  button.removeAttribute('data-failed');
  let message = ok ? label : 'Copy failed';
  if (message === lastAnnouncement) message += '\u00A0';
  lastAnnouncement = message;

  tip.textContent = '';
  void button.offsetWidth;
  button.setAttribute(ok ? 'data-copied' : 'data-failed', '');
  requestAnimationFrame(() => {
    tip.textContent = message;
  });

  copyTimers.set(
    button,
    setTimeout(() => {
      button.removeAttribute('data-copied');
      button.removeAttribute('data-failed');
      tip.textContent = '';
    }, 2000)
  );
}

function legacyCopyText(text) {
  const previousFocus = document.activeElement;
  const field = Object.assign(document.createElement('textarea'), { value: text });
  field.setAttribute('readonly', '');
  field.style.cssText = 'position:fixed;inset-block-start:0;opacity:0';
  document.body.append(field);
  field.select();
  try {
    return document.execCommand('copy');
  } finally {
    field.remove();
    previousFocus?.focus({ preventScroll: true });
  }
}

async function handleCopyCommand(button, target, command) {
  if (!state.matrix) return;
  if (command === '--copy-svg') {
    const text = target.value || state.lastSVG;
    if (!text) return;
    try {
      await navigator.clipboard.writeText(text);
      reportCopy(button, true, 'Copied SVG');
    } catch {
      reportCopy(button, legacyCopyText(text), 'Copied SVG');
    }
    return;
  }

  if (command === '--copy-png') {
    try {
      if (!navigator.clipboard || typeof ClipboardItem === 'undefined') {
        throw new Error('Image clipboard unsupported');
      }
      const blob = await renderPNGBlob(state.matrix, state.style, state.exportSize, {
        badgeImageElement: state.badgeImageElement,
      });
      await navigator.clipboard.write([new ClipboardItem({ 'image/png': blob })]);
      reportCopy(button, true, 'Copied PNG');
    } catch {
      reportCopy(button, false, 'Copy failed');
    }
  }
}

if ('CommandEvent' in window) {
  document.addEventListener(
    'command',
    (event) => {
      if (event.command.startsWith('--copy')) {
        handleCopyCommand(event.source, event.target, event.command);
      }
    },
    true
  );
} else {
  document.addEventListener('click', (event) => {
    if (event.defaultPrevented) return;
    const button = event.target.closest('button[command^="--copy"]');
    if (!button) return;
    const target = document.getElementById(button.getAttribute('commandfor'));
    if (target) {
      handleCopyCommand(button, target, button.getAttribute('command'));
    }
  });
}

function triggerDownload(blob, filename) {
  const url = URL.createObjectURL(blob);
  const a = document.createElement('a');
  a.href = url;
  a.download = filename;
  document.body.append(a);
  a.click();
  a.remove();
  setTimeout(() => URL.revokeObjectURL(url), 1000);
}

function syncStyleControlsFromState() {
  el('module-style').value = state.style.moduleStyle;
  el('eye-style-group').querySelectorAll('.seg-btn').forEach((btn) => {
    btn.classList.toggle('active', btn.dataset.eye === state.style.eyeStyle);
  });
  el('fg-color').value = state.style.foregroundColor;
  el('use-gradient').checked = state.style.useGradient;
  el('gradient-controls').classList.toggle('hidden', !state.style.useGradient);
  el('grad-end-color').value = state.style.gradientEndColor;
  el('grad-dir-group').querySelectorAll('.seg-btn').forEach((btn) => {
    btn.classList.toggle('active', btn.dataset.gradDir === state.style.gradientDirection);
  });
  el('use-eye-color').checked = state.style.useCustomEyeColor;
  el('eye-color-row').classList.toggle('hidden', !state.style.useCustomEyeColor);
  el('eye-color').value = state.style.eyeColor;
  el('transparent-bg').checked = state.style.transparentBackground;
  el('bg-color').value = state.style.backgroundColor;
  el('bg-color-row').classList.toggle(
    'hidden',
    state.style.transparentBackground && state.style.frameStyle === 'none'
  );
}

function applyLogoFile(file) {
  if (!file || !file.type.startsWith('image/')) return;
  const reader = new FileReader();
  reader.onload = () => {
    const dataUrl = reader.result;
    const img = new Image();
    img.onload = () => {
      state.badgeImageElement = img;
      state.style.badgeKind = 'image';
      state.style.badgeImageDataUrl = dataUrl;
      state.style.badgeImageName = file.name || 'Logo image';
      state.style.badgeImageAspectRatio =
        img.naturalWidth && img.naturalHeight ? img.naturalWidth / img.naturalHeight : 1.0;
      el('logo-name').textContent = state.style.badgeImageName;
      el('logo-meta').classList.remove('hidden');
      selectBadgeKind('image');
      selectInspectorTab('badge');
      regenerate();
    };
    img.src = dataUrl;
  };
  reader.readAsDataURL(file);
}

function selectInspectorTab(name) {
  const tabs = ['content', 'style', 'badge'];
  for (const t of tabs) {
    el(`tab-${t}`).setAttribute('aria-selected', String(t === name));
    el(`panel-${t}`).classList.toggle('hidden', t !== name);
  }
}

function selectBadgeKind(kind) {
  state.style.badgeKind = kind;
  el('badge-kind-group').querySelectorAll('.seg-btn').forEach((btn) => {
    btn.classList.toggle('active', btn.dataset.badgeKind === kind);
  });
  el('badge-shape-controls').classList.toggle('hidden', kind !== 'shape');
  el('badge-text-controls').classList.toggle('hidden', kind !== 'text');
  el('badge-image-controls').classList.toggle('hidden', kind !== 'image');
  el('badge-geometry-controls').classList.toggle('hidden', kind === 'none');
}

function syncRenderButtons() {
  el('logo-render-group').querySelectorAll('.seg-btn').forEach((btn) => {
    btn.classList.toggle('active', btn.dataset.logoRender === state.style.badgeRenderStyle);
  });
  const shapeMode = state.style.badgeRenderStyle === 'bakedIn' ? 'bakedIn' : 'twoTone';
  el('shape-render-group').querySelectorAll('.seg-btn').forEach((btn) => {
    btn.classList.toggle('active', btn.dataset.shapeRender === shapeMode);
  });
}

function initUI() {
  // Inspector tabs
  ['content', 'style', 'badge'].forEach((t) => {
    el(`tab-${t}`).addEventListener('click', () => selectInspectorTab(t));
  });

  // Payload kind chips
  document.querySelectorAll('.kind-chip').forEach((btn) => {
    btn.addEventListener('click', () => {
      const kind = btn.dataset.kind;
      state.draft.kind = kind;
      document.querySelectorAll('.kind-chip').forEach((b) => b.classList.toggle('active', b === btn));
      ['textOrURL', 'wifi', 'contact', 'email', 'phoneOrSMS'].forEach((k) => {
        el(`fields-${k}`).classList.toggle('hidden', k !== kind);
      });
      regenerate();
    });
  });

  // Bind text inputs
  const bindInput = (id, target, key) => {
    el(id).addEventListener('input', (e) => {
      target[key] = e.target.value;
      regenerate();
    });
  };
  bindInput('input-text', state.draft, 'text');
  bindInput('wifi-ssid', state.draft, 'wifiSSID');
  bindInput('wifi-password', state.draft, 'wifiPassword');
  bindInput('contact-first', state.draft, 'contactFirstName');
  bindInput('contact-last', state.draft, 'contactLastName');
  bindInput('contact-org', state.draft, 'contactOrganization');
  bindInput('contact-title', state.draft, 'contactTitle');
  bindInput('contact-phone', state.draft, 'contactPhone');
  bindInput('contact-email', state.draft, 'contactEmail');
  bindInput('contact-website', state.draft, 'contactWebsite');
  bindInput('contact-note', state.draft, 'contactNote');
  bindInput('email-to', state.draft, 'emailAddress');
  bindInput('email-subject', state.draft, 'emailSubject');
  bindInput('email-body', state.draft, 'emailBody');
  bindInput('phone-number', state.draft, 'phoneNumber');
  bindInput('sms-body', state.draft, 'smsBody');
  bindInput('frame-caption', state.style, 'frameCaption');
  bindInput('badge-text', state.style, 'badgeText');

  el('wifi-enc').addEventListener('change', (e) => {
    state.draft.wifiEncryption = e.target.value;
    el('wifi-password-row').classList.toggle('hidden', e.target.value === 'nopass');
    regenerate();
  });

  el('wifi-hidden').addEventListener('change', (e) => {
    state.draft.wifiHidden = e.target.checked;
    regenerate();
  });

  document.querySelectorAll('[data-phone-mode]').forEach((btn) => {
    btn.addEventListener('click', () => {
      state.draft.phoneMode = btn.dataset.phoneMode;
      document.querySelectorAll('[data-phone-mode]').forEach((b) => b.classList.toggle('active', b === btn));
      el('sms-body-row').classList.toggle('hidden', state.draft.phoneMode !== 'sms');
      regenerate();
    });
  });

  // ECL & Size
  el('ecl-group').querySelectorAll('.seg-btn').forEach((btn) => {
    btn.addEventListener('click', () => {
      state.style.errorCorrection = btn.dataset.ecl;
      regenerate();
    });
  });

  el('size-group').querySelectorAll('.seg-btn').forEach((btn) => {
    btn.addEventListener('click', () => {
      state.exportSize = Number(btn.dataset.size);
      el('size-group').querySelectorAll('.seg-btn').forEach((b) => b.classList.toggle('active', b === btn));
      regenerate();
    });
  });

  // Presets
  const presetGrid = el('preset-grid');
  for (const preset of STYLE_PRESETS) {
    const btn = document.createElement('button');
    btn.type = 'button';
    btn.className = 'preset-btn';
    const swatch = document.createElement('span');
    swatch.className = 'preset-swatch';
    swatch.style.background = preset.swatchBackground;
    const dot = document.createElement('span');
    dot.className = 'preset-dot';
    dot.style.background = `linear-gradient(135deg, ${preset.swatchStart}, ${preset.swatchEnd})`;
    swatch.append(dot);
    const label = document.createElement('span');
    label.textContent = preset.name;
    btn.append(swatch, label);
    btn.addEventListener('click', () => {
      Object.assign(state.style, preset.patch);
      syncStyleControlsFromState();
      regenerate();
    });
    presetGrid.append(btn);
  }

  // Geometry & Colors
  el('module-style').addEventListener('change', (e) => {
    state.style.moduleStyle = e.target.value;
    regenerate();
  });

  el('eye-style-group').querySelectorAll('.seg-btn').forEach((btn) => {
    btn.addEventListener('click', () => {
      state.style.eyeStyle = btn.dataset.eye;
      el('eye-style-group').querySelectorAll('.seg-btn').forEach((b) => b.classList.toggle('active', b === btn));
      regenerate();
    });
  });

  const quietInput = el('quiet-zone');
  updateRangeProgress(quietInput);
  quietInput.addEventListener('input', (e) => {
    state.style.quietZone = Number(e.target.value);
    el('quiet-zone-val').textContent = `${state.style.quietZone} ${state.style.quietZone === 1 ? 'module' : 'modules'}`;
    updateRangeProgress(e.target);
    regenerate();
  });

  el('fg-color').addEventListener('input', (e) => {
    state.style.foregroundColor = e.target.value.toUpperCase();
    regenerate();
  });
  el('use-gradient').addEventListener('change', (e) => {
    state.style.useGradient = e.target.checked;
    el('gradient-controls').classList.toggle('hidden', !e.target.checked);
    regenerate();
  });
  el('grad-end-color').addEventListener('input', (e) => {
    state.style.gradientEndColor = e.target.value.toUpperCase();
    regenerate();
  });
  el('grad-dir-group').querySelectorAll('.seg-btn').forEach((btn) => {
    btn.addEventListener('click', () => {
      state.style.gradientDirection = btn.dataset.gradDir;
      el('grad-dir-group').querySelectorAll('.seg-btn').forEach((b) => b.classList.toggle('active', b === btn));
      regenerate();
    });
  });
  el('use-eye-color').addEventListener('change', (e) => {
    state.style.useCustomEyeColor = e.target.checked;
    el('eye-color-row').classList.toggle('hidden', !e.target.checked);
    regenerate();
  });
  el('eye-color').addEventListener('input', (e) => {
    state.style.eyeColor = e.target.value.toUpperCase();
    regenerate();
  });
  el('transparent-bg').addEventListener('change', (e) => {
    state.style.transparentBackground = e.target.checked;
    el('bg-color-row').classList.toggle('hidden', e.target.checked && state.style.frameStyle === 'none');
    regenerate();
  });
  el('bg-color').addEventListener('input', (e) => {
    state.style.backgroundColor = e.target.value.toUpperCase();
    regenerate();
  });

  // Frame
  el('frame-style-group').querySelectorAll('.seg-btn').forEach((btn) => {
    btn.addEventListener('click', () => {
      state.style.frameStyle = btn.dataset.frame;
      el('frame-style-group').querySelectorAll('.seg-btn').forEach((b) => b.classList.toggle('active', b === btn));
      el('frame-caption-row').classList.toggle('hidden', state.style.frameStyle === 'none');
      el('bg-color-row').classList.toggle(
        'hidden',
        state.style.transparentBackground && state.style.frameStyle === 'none'
      );
      regenerate();
    });
  });

  // Badge kind
  el('badge-kind-group').querySelectorAll('.seg-btn').forEach((btn) => {
    btn.addEventListener('click', () => {
      selectBadgeKind(btn.dataset.badgeKind);
      regenerate();
    });
  });

  // Built-in shapes grid
  const shapeGrid = el('shape-grid');
  for (const shape of BUILT_IN_SHAPES) {
    const btn = document.createElement('button');
    btn.type = 'button';
    btn.className = `shape-btn${shape.id === state.style.badgeBuiltInShape ? ' active' : ''}`;
    btn.dataset.shapeId = shape.id;
    btn.innerHTML = `<svg viewBox="0 0 100 100" aria-hidden="true"><path d="${shape.path}"${shape.evenOdd ? ' fill-rule="evenodd"' : ''}/></svg><span>${shape.name}</span>`;
    btn.addEventListener('click', () => {
      state.style.badgeBuiltInShape = shape.id;
      shapeGrid.querySelectorAll('.shape-btn').forEach((b) => b.classList.toggle('active', b === btn));
      regenerate();
    });
    shapeGrid.append(btn);
  }

  el('shape-render-group').querySelectorAll('.seg-btn').forEach((btn) => {
    btn.addEventListener('click', () => {
      state.style.badgeRenderStyle = btn.dataset.shapeRender;
      syncRenderButtons();
      regenerate();
    });
  });

  el('logo-render-group').querySelectorAll('.seg-btn').forEach((btn) => {
    btn.addEventListener('click', () => {
      state.style.badgeRenderStyle = btn.dataset.logoRender;
      syncRenderButtons();
      regenerate();
    });
  });

  el('shape-invert').addEventListener('change', (e) => {
    state.style.badgeInvert = e.target.checked;
    regenerate();
  });
  el('logo-invert').addEventListener('change', (e) => {
    state.style.badgeInvert = e.target.checked;
    regenerate();
  });

  const threshInput = el('badge-threshold');
  updateRangeProgress(threshInput);
  threshInput.addEventListener('input', (e) => {
    state.style.badgeThreshold = Number(e.target.value) / 100;
    el('badge-threshold-val').textContent = `${e.target.value}%`;
    updateRangeProgress(e.target);
    regenerate();
  });

  const emojiGrid = el('emoji-grid');
  for (const emoji of QUICK_EMOJIS) {
    const btn = document.createElement('button');
    btn.type = 'button';
    btn.className = 'emoji-btn';
    btn.textContent = emoji;
    btn.setAttribute('aria-label', `Use ${emoji} badge`);
    btn.addEventListener('click', () => {
      state.style.badgeText = emoji;
      el('badge-text').value = emoji;
      regenerate();
    });
    emojiGrid.append(btn);
  }

  el('badge-file').addEventListener('change', (e) => {
    const file = e.target.files?.[0];
    if (file) applyLogoFile(file);
    e.target.value = '';
  });

  el('clear-logo-btn').addEventListener('click', () => {
    state.badgeImageElement = null;
    state.style.badgeImageDataUrl = null;
    state.style.badgeImageName = null;
    state.style.badgeImageAspectRatio = 1.0;
    el('logo-meta').classList.add('hidden');
    regenerate();
  });

  el('badge-shape-group').querySelectorAll('.seg-btn').forEach((btn) => {
    btn.addEventListener('click', () => {
      state.style.badgeShape = btn.dataset.badgeShape;
      el('badge-shape-group').querySelectorAll('.seg-btn').forEach((b) => b.classList.toggle('active', b === btn));
      regenerate();
    });
  });

  const badgeScaleInput = el('badge-scale');
  updateRangeProgress(badgeScaleInput);
  badgeScaleInput.addEventListener('input', (e) => {
    state.style.badgeScale = Number(e.target.value) / 100;
    el('badge-scale-val').textContent = `${e.target.value}%`;
    updateRangeProgress(e.target);
    regenerate();
  });

  // Downloads
  el('download-svg-btn').addEventListener('click', () => {
    if (!state.matrix) return;
    const svg = renderSVG(state.matrix, state.style, state.exportSize, {
      badgeImageElement: state.badgeImageElement,
    });
    const blob = new Blob([svg], { type: 'image/svg+xml;charset=utf-8' });
    triggerDownload(blob, `${suggestedFileStem(state.draft)}.svg`);
  });

  el('download-png-btn').addEventListener('click', async () => {
    if (!state.matrix) return;
    const blob = await renderPNGBlob(state.matrix, state.style, state.exportSize, {
      badgeImageElement: state.badgeImageElement,
    });
    triggerDownload(blob, `${suggestedFileStem(state.draft)}.png`);
  });

  // Drag & drop logo onto stage
  const stage = el('preview-stage');
  const overlay = el('drop-overlay');
  let dragDepth = 0;
  stage.addEventListener('dragenter', (e) => {
    e.preventDefault();
    dragDepth += 1;
    overlay.classList.remove('hidden');
  });
  stage.addEventListener('dragover', (e) => {
    e.preventDefault();
  });
  stage.addEventListener('dragleave', () => {
    dragDepth = Math.max(0, dragDepth - 1);
    if (dragDepth === 0) overlay.classList.add('hidden');
  });
  stage.addEventListener('drop', (e) => {
    e.preventDefault();
    dragDepth = 0;
    overlay.classList.add('hidden');
    const file = e.dataTransfer?.files?.[0];
    if (file) applyLogoFile(file);
  });

  window.addEventListener('paste', (e) => {
    const item = Array.from(e.clipboardData?.items || []).find((i) => i.type.startsWith('image/'));
    if (item) {
      const file = item.getAsFile();
      if (file) applyLogoFile(file);
    }
  });

  regenerate();
}

initUI();
