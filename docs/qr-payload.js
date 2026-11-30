// Structured QR payload builders — 1:1 mirror of VibeQR/Engine/QRPayload.swift.

export function escapeWiFi(value) {
  return String(value).replace(/([\\;,"':])/g, (match) =>
    match === "'" ? "'" : `\\${match}`
  );
}

export function escapeVCard(value) {
  return String(value)
    .replace(/\r/g, '')
    .replace(/\\/g, '\\\\')
    .replace(/;/g, '\\;')
    .replace(/,/g, '\\,')
    .replace(/\n/g, '\\n');
}

export function buildPayload(draft) {
  switch (draft.kind) {
    case 'textOrURL':
      return (draft.text || '').replace(/^\n+|\n+$/g, '');

    case 'wifi': {
      const ssid = (draft.wifiSSID || '').trim();
      if (!ssid) return '';
      const enc = draft.wifiEncryption || 'WPA';
      const parts = [`T:${enc}`, `S:${escapeWiFi(ssid)}`];
      if (enc !== 'nopass') {
        parts.push(`P:${escapeWiFi(draft.wifiPassword || '')}`);
      }
      if (draft.wifiHidden) {
        parts.push('H:true');
      }
      return `WIFI:${parts.join(';')};;`;
    }

    case 'contact': {
      const first = (draft.contactFirstName || '').trim();
      const last = (draft.contactLastName || '').trim();
      const org = (draft.contactOrganization || '').trim();
      const title = (draft.contactTitle || '').trim();
      const phone = (draft.contactPhone || '').trim();
      const email = (draft.contactEmail || '').trim();
      const website = (draft.contactWebsite || '').trim();
      const note = (draft.contactNote || '').trim();
      const fullName = [first, last].filter(Boolean).join(' ');
      if (!fullName && !org && !phone && !email) return '';

      const lines = [
        'BEGIN:VCARD',
        'VERSION:3.0',
        `N:${escapeVCard(last)};${escapeVCard(first)};;;`,
        `FN:${escapeVCard(fullName || org)}`,
      ];
      if (org) lines.push(`ORG:${escapeVCard(org)}`);
      if (title) lines.push(`TITLE:${escapeVCard(title)}`);
      if (phone) lines.push(`TEL;TYPE=CELL:${phone}`);
      if (email) lines.push(`EMAIL:${email}`);
      if (website) lines.push(`URL:${website}`);
      if (note) lines.push(`NOTE:${escapeVCard(note)}`);
      lines.push('END:VCARD');
      return lines.join('\n');
    }

    case 'email': {
      const to = (draft.emailAddress || '').trim();
      if (!to) return '';
      const subject = (draft.emailSubject || '').trim();
      const body = (draft.emailBody || '').trim();
      const params = [];
      if (subject) params.push(`subject=${encodeURIComponent(subject)}`);
      if (body) params.push(`body=${encodeURIComponent(body)}`);
      return params.length ? `mailto:${to}?${params.join('&')}` : `mailto:${to}`;
    }

    case 'phoneOrSMS': {
      const digits = (draft.phoneNumber || '').trim();
      if (!digits) return '';
      if (draft.phoneMode === 'call') {
        return `tel:${digits}`;
      }
      const body = (draft.smsBody || '').trim();
      return body ? `SMSTO:${digits}:${body}` : `SMSTO:${digits}:`;
    }

    default:
      return '';
  }
}

export function suggestedFileStem(draft) {
  let raw = 'vibeqr';
  if (draft.kind === 'textOrURL') {
    try {
      const url = new URL((draft.text || '').trim());
      if (url.hostname) raw = url.hostname.replace(/^www\./, '');
    } catch {
      raw = 'vibeqr';
    }
  } else if (draft.kind === 'wifi') {
    raw = draft.wifiSSID ? `wifi-${draft.wifiSSID}` : 'wifi';
  } else if (draft.kind === 'contact') {
    const name = [draft.contactFirstName, draft.contactLastName].filter(Boolean).join('-');
    raw = name ? `contact-${name}` : 'contact';
  } else if (draft.kind === 'email') {
    raw = draft.emailAddress ? `email-${draft.emailAddress}` : 'email';
  } else if (draft.kind === 'phoneOrSMS') {
    raw = draft.phoneNumber ? `${draft.phoneMode || 'sms'}-${draft.phoneNumber}` : 'phone';
  }

  const cleaned = raw
    .toLowerCase()
    .replace(/[^a-z0-9_-]+/g, '-')
    .replace(/^-+|-+$/g, '')
    .slice(0, 40);
  return cleaned || 'vibeqr';
}
