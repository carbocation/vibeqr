// Pure, zero-dependency ISO/IEC 18004 QR Code encoder (Versions 1–40, L/M/Q/H).
// 1:1 mirror of VibeQR/Engine/QREncoder.swift.

export const ErrorCorrectionLevel = Object.freeze({
  L: { id: 'L', title: 'Low (7%)', formatBits: 1, tableIndex: 0 },
  M: { id: 'M', title: 'Medium (15%)', formatBits: 0, tableIndex: 1 },
  Q: { id: 'Q', title: 'Quartile (25%)', formatBits: 3, tableIndex: 2 },
  H: { id: 'H', title: 'High (30%)', formatBits: 2, tableIndex: 3 },
});

export const ModuleRole = Object.freeze({
  DATA: 0,
  FINDER: 1,
  SEPARATOR: 2,
  ALIGNMENT: 3,
  TIMING: 4,
  FORMAT: 5,
  VERSION: 6,
});

const ALPHANUMERIC_CHARSET = '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ $%*+-./:';

const ECC_CODEWORDS_PER_BLOCK = [
  // L
  [
    7, 10, 15, 20, 26, 18, 20, 24, 30, 18,
    20, 24, 26, 30, 22, 24, 28, 30, 28, 28,
    28, 28, 30, 30, 26, 28, 30, 30, 30, 30,
    30, 30, 30, 30, 30, 30, 30, 30, 30, 30,
  ],
  // M
  [
    10, 16, 26, 18, 24, 16, 18, 22, 22, 26,
    30, 22, 22, 24, 24, 28, 28, 26, 26, 26,
    26, 28, 28, 28, 28, 28, 28, 28, 28, 28,
    28, 28, 28, 28, 28, 28, 28, 28, 28, 28,
  ],
  // Q
  [
    13, 22, 18, 26, 18, 24, 18, 22, 20, 24,
    28, 26, 24, 20, 30, 24, 28, 28, 26, 30,
    28, 30, 30, 30, 30, 28, 30, 30, 30, 30,
    30, 30, 30, 30, 30, 30, 30, 30, 30, 30,
  ],
  // H
  [
    17, 28, 22, 16, 22, 28, 26, 26, 24, 28,
    24, 28, 22, 24, 24, 30, 28, 28, 26, 28,
    30, 24, 30, 30, 30, 30, 30, 30, 30, 30,
    30, 30, 30, 30, 30, 30, 30, 30, 30, 30,
  ],
];

const NUM_ERROR_CORRECTION_BLOCKS = [
  // L
  [
    1, 1, 1, 1, 1, 2, 2, 2, 2, 4,
    4, 4, 4, 4, 6, 6, 6, 6, 7, 8,
    8, 9, 9, 10, 12, 12, 12, 13, 14, 15,
    16, 17, 18, 19, 19, 20, 21, 22, 24, 25,
  ],
  // M
  [
    1, 1, 1, 2, 2, 4, 4, 4, 5, 5,
    5, 8, 9, 9, 10, 10, 11, 13, 14, 16,
    17, 17, 18, 20, 21, 23, 25, 26, 28, 29,
    31, 33, 35, 37, 38, 40, 43, 45, 47, 49,
  ],
  // Q
  [
    1, 1, 2, 2, 4, 4, 6, 6, 8, 8,
    8, 10, 12, 16, 12, 17, 16, 18, 21, 20,
    23, 23, 25, 27, 29, 34, 34, 35, 38, 40,
    43, 45, 48, 51, 53, 56, 59, 62, 65, 68,
  ],
  // H
  [
    1, 1, 2, 4, 4, 4, 5, 6, 8, 8,
    11, 11, 16, 16, 18, 16, 19, 21, 25, 25,
    25, 34, 30, 32, 35, 37, 40, 42, 45, 48,
    51, 54, 57, 60, 63, 66, 70, 74, 77, 81,
  ],
];

const MODE_INFO = {
  numeric: { indicator: 0x1, widths: [10, 12, 14] },
  alphanumeric: { indicator: 0x2, widths: [9, 11, 13] },
  byte: { indicator: 0x4, widths: [8, 16, 16] },
};

function charCountBitWidth(mode, version) {
  const idx = version <= 9 ? 0 : version <= 26 ? 1 : 2;
  return MODE_INFO[mode].widths[idx];
}

export function numRawDataModules(version) {
  let result = (16 * version + 128) * version + 64;
  if (version >= 2) {
    const numAlign = Math.floor(version / 7) + 2;
    result -= (25 * numAlign - 10) * numAlign - 55;
    if (version >= 7) {
      result -= 36;
    }
  }
  return result;
}

export function dataCodewordsCount(version, eclKey) {
  const ecl = ErrorCorrectionLevel[eclKey] || ErrorCorrectionLevel.M;
  const total = Math.floor(numRawDataModules(version) / 8);
  const eccPerBlock = ECC_CODEWORDS_PER_BLOCK[ecl.tableIndex][version - 1];
  const blocks = NUM_ERROR_CORRECTION_BLOCKS[ecl.tableIndex][version - 1];
  return total - eccPerBlock * blocks;
}

function selectMode(text) {
  if (/^[0-9]+$/.test(text)) return 'numeric';
  for (let i = 0; i < text.length; i++) {
    if (ALPHANUMERIC_CHARSET.indexOf(text[i]) === -1) {
      return 'byte';
    }
  }
  return 'alphanumeric';
}

function appendBits(bits, value, length) {
  for (let i = length - 1; i >= 0; i--) {
    bits.push(((value >>> i) & 1) !== 0);
  }
}

function encodeSegment(text, mode) {
  const bits = [];
  if (mode === 'numeric') {
    for (let i = 0; i < text.length; ) {
      const rem = text.length - i;
      if (rem >= 3) {
        const val = parseInt(text.slice(i, i + 3), 10);
        appendBits(bits, val, 10);
        i += 3;
      } else if (rem === 2) {
        const val = parseInt(text.slice(i, i + 2), 10);
        appendBits(bits, val, 7);
        i += 2;
      } else {
        const val = parseInt(text[i], 10);
        appendBits(bits, val, 4);
        i += 1;
      }
    }
    return { charCount: text.length, bits };
  }

  if (mode === 'alphanumeric') {
    for (let i = 0; i < text.length; ) {
      if (i + 1 < text.length) {
        const v1 = ALPHANUMERIC_CHARSET.indexOf(text[i]);
        const v2 = ALPHANUMERIC_CHARSET.indexOf(text[i + 1]);
        appendBits(bits, v1 * 45 + v2, 11);
        i += 2;
      } else {
        const v1 = ALPHANUMERIC_CHARSET.indexOf(text[i]);
        appendBits(bits, v1, 6);
        i += 1;
      }
    }
    return { charCount: text.length, bits };
  }

  const utf8Bytes = new TextEncoder().encode(text);
  for (const byte of utf8Bytes) {
    appendBits(bits, byte, 8);
  }
  return { charCount: utf8Bytes.length, bits };
}

function rsMultiply(x, y) {
  let z = 0;
  for (let i = 7; i >= 0; i--) {
    z = (z << 1) ^ ((z >>> 7) * 0x11d);
    z ^= ((y >>> i) & 1) * x;
  }
  return z & 0xff;
}

function rsComputeDivisor(degree) {
  const result = new Uint8Array(degree);
  result[degree - 1] = 1;
  let root = 1;
  for (let i = 0; i < degree; i++) {
    for (let j = 0; j < degree; j++) {
      result[j] = rsMultiply(result[j], root);
      if (j + 1 < degree) {
        result[j] ^= result[j + 1];
      }
    }
    root = rsMultiply(root, 0x02);
  }
  return result;
}

function rsComputeRemainder(data, divisor) {
  const result = new Uint8Array(divisor.length);
  for (const byte of data) {
    const factor = byte ^ result[0];
    result.copyWithin(0, 1);
    result[result.length - 1] = 0;
    for (let i = 0; i < divisor.length; i++) {
      result[i] ^= rsMultiply(divisor[i], factor);
    }
  }
  return result;
}

function addEccAndInterleave(dataBytes, version, ecl) {
  const numBlocks = NUM_ERROR_CORRECTION_BLOCKS[ecl.tableIndex][version - 1];
  const blockEccLen = ECC_CODEWORDS_PER_BLOCK[ecl.tableIndex][version - 1];
  const rawCodewords = Math.floor(numRawDataModules(version) / 8);
  const numShortBlocks = numBlocks - (rawCodewords % numBlocks);
  const shortBlockLen = Math.floor(rawCodewords / numBlocks);

  const rsDivisor = rsComputeDivisor(blockEccLen);
  const blocks = [];

  let k = 0;
  for (let i = 0; i < numBlocks; i++) {
    const datLen = shortBlockLen - blockEccLen + (i < numShortBlocks ? 0 : 1);
    const dat = dataBytes.slice(k, k + datLen);
    k += datLen;
    const ecc = rsComputeRemainder(dat, rsDivisor);
    const block = [];
    for (const b of dat) block.push(b);
    if (i < numShortBlocks) block.push(0);
    for (const b of ecc) block.push(b);
    blocks.push(block);
  }

  const result = [];
  for (let i = 0; i < blocks[0].length; i++) {
    for (let j = 0; j < blocks.length; j++) {
      if (i !== shortBlockLen - blockEccLen || j >= numShortBlocks) {
        result.push(blocks[j][i]);
      }
    }
  }
  return result;
}

function alignmentPatternPositions(version, size) {
  if (version === 1) return [];
  const numAlign = Math.floor(version / 7) + 2;
  const step =
    version === 32
      ? 26
      : Math.floor((version * 4 + numAlign * 2 + 1) / (numAlign * 2 - 2)) * 2;
  const result = [6];
  let pos = size - 7;
  while (result.length < numAlign) {
    result.splice(1, 0, pos);
    pos -= step;
  }
  return result;
}

function setFunctionModule(x, y, isDark, role, size, modules, isFunction, roles) {
  const idx = y * size + x;
  modules[idx] = isDark ? 1 : 0;
  isFunction[idx] = 1;
  roles[idx] = role;
}

function drawFinderPattern(cx, cy, size, modules, isFunction, roles) {
  for (let dy = -4; dy <= 4; dy++) {
    for (let dx = -4; dx <= 4; dx++) {
      const x = cx + dx;
      const y = cy + dy;
      if (x < 0 || x >= size || y < 0 || y >= size) continue;
      const dist = Math.max(Math.abs(dx), Math.abs(dy));
      const isDark = dist !== 2 && dist !== 4;
      const role = dist === 4 ? ModuleRole.SEPARATOR : ModuleRole.FINDER;
      setFunctionModule(x, y, isDark, role, size, modules, isFunction, roles);
    }
  }
}

function drawAlignmentPattern(cx, cy, size, modules, isFunction, roles) {
  for (let dy = -2; dy <= 2; dy++) {
    for (let dx = -2; dx <= 2; dx++) {
      const dist = Math.max(Math.abs(dx), Math.abs(dy));
      setFunctionModule(cx + dx, cy + dy, dist !== 1, ModuleRole.ALIGNMENT, size, modules, isFunction, roles);
    }
  }
}

function drawFormatBits(ecl, mask, size, modules, isFunction, roles) {
  const data = (ecl.formatBits << 3) | mask;
  let rem = data;
  for (let i = 0; i < 10; i++) {
    rem = (rem << 1) ^ ((rem >>> 9) * 0x537);
  }
  const bits = ((data << 10) | rem) ^ 0x5412;

  for (let i = 0; i <= 5; i++) {
    setFunctionModule(8, i, ((bits >>> i) & 1) !== 0, ModuleRole.FORMAT, size, modules, isFunction, roles);
  }
  setFunctionModule(8, 7, ((bits >>> 6) & 1) !== 0, ModuleRole.FORMAT, size, modules, isFunction, roles);
  setFunctionModule(8, 8, ((bits >>> 7) & 1) !== 0, ModuleRole.FORMAT, size, modules, isFunction, roles);
  setFunctionModule(7, 8, ((bits >>> 8) & 1) !== 0, ModuleRole.FORMAT, size, modules, isFunction, roles);
  for (let i = 9; i < 15; i++) {
    setFunctionModule(14 - i, 8, ((bits >>> i) & 1) !== 0, ModuleRole.FORMAT, size, modules, isFunction, roles);
  }

  for (let i = 0; i < 8; i++) {
    setFunctionModule(size - 1 - i, 8, ((bits >>> i) & 1) !== 0, ModuleRole.FORMAT, size, modules, isFunction, roles);
  }
  for (let i = 8; i < 15; i++) {
    setFunctionModule(8, size - 15 + i, ((bits >>> i) & 1) !== 0, ModuleRole.FORMAT, size, modules, isFunction, roles);
  }
  setFunctionModule(8, size - 8, true, ModuleRole.FORMAT, size, modules, isFunction, roles);
}

function drawVersionBits(version, size, modules, isFunction, roles) {
  let rem = version;
  for (let i = 0; i < 12; i++) {
    rem = (rem << 1) ^ ((rem >>> 11) * 0x1f25);
  }
  const bits = (version << 12) | rem;
  for (let i = 0; i < 18; i++) {
    const isDark = ((bits >>> i) & 1) !== 0;
    const a = size - 11 + (i % 3);
    const b = Math.floor(i / 3);
    setFunctionModule(a, b, isDark, ModuleRole.VERSION, size, modules, isFunction, roles);
    setFunctionModule(b, a, isDark, ModuleRole.VERSION, size, modules, isFunction, roles);
  }
}

function drawFunctionPatterns(version, size, ecl, modules, isFunction, roles) {
  for (let i = 0; i < size; i++) {
    setFunctionModule(6, i, i % 2 === 0, ModuleRole.TIMING, size, modules, isFunction, roles);
    setFunctionModule(i, 6, i % 2 === 0, ModuleRole.TIMING, size, modules, isFunction, roles);
  }

  drawFinderPattern(3, 3, size, modules, isFunction, roles);
  drawFinderPattern(size - 4, 3, size, modules, isFunction, roles);
  drawFinderPattern(3, size - 4, size, modules, isFunction, roles);

  const alignPos = alignmentPatternPositions(version, size);
  const numAlign = alignPos.length;
  for (let i = 0; i < numAlign; i++) {
    for (let j = 0; j < numAlign; j++) {
      if ((i === 0 && j === 0) || (i === 0 && j === numAlign - 1) || (i === numAlign - 1 && j === 0)) {
        continue;
      }
      drawAlignmentPattern(alignPos[i], alignPos[j], size, modules, isFunction, roles);
    }
  }

  drawFormatBits(ecl, 0, size, modules, isFunction, roles);
  if (version >= 7) {
    drawVersionBits(version, size, modules, isFunction, roles);
  }
}

function drawCodewords(data, size, isFunction, modules) {
  let bitIndex = 0;
  for (let right = size - 1; right >= 1; right -= 2) {
    if (right === 6) right = 5;
    for (let vert = 0; vert < size; vert++) {
      for (let j = 0; j < 2; j++) {
        const x = right - j;
        const upward = ((right + 1) & 2) === 0;
        const y = upward ? size - 1 - vert : vert;
        const idx = y * size + x;
        if (!isFunction[idx] && bitIndex < data.length * 8) {
          const byteVal = data[bitIndex >>> 3];
          const shift = 7 - (bitIndex & 7);
          modules[idx] = (byteVal >>> shift) & 1;
          bitIndex++;
        }
      }
    }
  }
}

function maskInvert(mask, x, y) {
  switch (mask) {
    case 0: return (x + y) % 2 === 0;
    case 1: return y % 2 === 0;
    case 2: return x % 3 === 0;
    case 3: return (x + y) % 3 === 0;
    case 4: return (Math.floor(x / 3) + Math.floor(y / 2)) % 2 === 0;
    case 5: return ((x * y) % 2) + ((x * y) % 3) === 0;
    case 6: return (((x * y) % 2) + ((x * y) % 3)) % 2 === 0;
    case 7: return (((x + y) % 2) + ((x * y) % 3)) % 2 === 0;
    default: return false;
  }
}

function applyMask(mask, size, isFunction, modules) {
  for (let y = 0; y < size; y++) {
    for (let x = 0; x < size; x++) {
      const idx = y * size + x;
      if (isFunction[idx]) continue;
      if (maskInvert(mask, x, y)) modules[idx] ^= 1;
    }
  }
}

function buildInterleavedCodewordBlockMap(version, ecl) {
  const numBlocks = NUM_ERROR_CORRECTION_BLOCKS[ecl.tableIndex][version - 1];
  const blockEccLen = ECC_CODEWORDS_PER_BLOCK[ecl.tableIndex][version - 1];
  const rawCodewords = Math.floor(numRawDataModules(version) / 8);
  const numShortBlocks = numBlocks - (rawCodewords % numBlocks);
  const shortBlockLen = Math.floor(rawCodewords / numBlocks);
  const maxBlockLen = shortBlockLen + 1;

  const blockDataLens = new Int32Array(numBlocks);
  const blockDataOffsets = new Int32Array(numBlocks);
  let dataOffset = 0;
  for (let b = 0; b < numBlocks; b++) {
    const datLen = shortBlockLen - blockEccLen + (b < numShortBlocks ? 0 : 1);
    blockDataLens[b] = datLen;
    blockDataOffsets[b] = dataOffset;
    dataOffset += datLen;
  }

  const cwToBlock = new Uint8Array(rawCodewords);
  const cwToLocalByte = new Uint16Array(rawCodewords);
  let cw = 0;
  for (let i = 0; i < maxBlockLen; i++) {
    for (let j = 0; j < numBlocks; j++) {
      if (i !== shortBlockLen - blockEccLen || j >= numShortBlocks) {
        cwToBlock[cw] = j;
        cwToLocalByte[cw] = i < blockDataLens[j] ? i : i - (j < numShortBlocks ? 1 : 0);
        cw++;
      }
    }
  }
  return {
    numBlocks,
    blockEccLen,
    rawCodewords,
    maxCorrectablePerBlock: Math.floor(blockEccLen / 2),
    blockDataLens,
    blockDataOffsets,
    cwToBlock,
    cwToLocalByte,
  };
}

function bitsetGet(row, bit) {
  return ((row[bit >>> 5] >>> (bit & 31)) & 1) !== 0;
}

function bitsetSet(row, bit) {
  row[bit >>> 5] |= 1 << (bit & 31);
}

function rsComputeUnitRemainder(datLen, lb, bitMask, divisor) {
  const result = new Uint8Array(divisor.length);
  for (let idx = lb; idx < datLen; idx++) {
    const byte = idx === lb ? bitMask : 0;
    const factor = byte ^ result[0];
    result.copyWithin(0, 1);
    result[result.length - 1] = 0;
    if (factor !== 0) {
      for (let i = 0; i < divisor.length; i++) {
        result[i] ^= rsMultiply(divisor[i], factor);
      }
    }
  }
  return result;
}

function precomputePaddingBasis(dataBytes, usedDataBytes, size, overlay, blockInfo, dataBitModules) {
  const { numBlocks, blockEccLen, rawCodewords, blockDataLens, blockDataOffsets, cwToBlock, cwToLocalByte } = blockInfo;
  const rsDivisor = rsComputeDivisor(blockEccLen);
  const blockPlans = new Array(numBlocks);
  const unitEccCache = new Map();
  let hasAnyFree = false;

  for (let b = 0; b < numBlocks; b++) {
    const dl = blockDataLens[b];
    const offset = blockDataOffsets[b];
    const totalBytes = dl + blockEccLen;
    const baseDat = dataBytes.slice(offset, offset + dl);
    const baseEcc = rsComputeRemainder(baseDat, rsDivisor);
    const baseCW = new Uint8Array(totalBytes);
    baseCW.set(baseDat, 0);
    baseCW.set(baseEcc, dl);

    const freeVars = [];
    for (let lb = 0; lb < dl; lb++) {
      if (offset + lb >= usedDataBytes) {
        for (let bit = 0; bit < 8; bit++) {
          const cacheKey = (dl << 12) | (lb << 3) | bit;
          let unitEcc = unitEccCache.get(cacheKey);
          if (!unitEcc) {
            unitEcc = rsComputeUnitRemainder(dl, lb, 1 << (7 - bit), rsDivisor);
            unitEccCache.set(cacheKey, unitEcc);
          }
          const vec = new Uint8Array(totalBytes);
          vec[lb] = 1 << (7 - bit);
          vec.set(unitEcc, dl);
          freeVars.push({ lb, bit, vec });
        }
      }
    }

    const numFree = freeVars.length;
    if (numFree === 0) {
      blockPlans[b] = null;
      continue;
    }

    hasAnyFree = true;
    const numWords = (numFree + 32) >>> 5;
    const cwTargets = [];

    for (let cw = 0; cw < rawCodewords; cw++) {
      if (cwToBlock[cw] !== b) continue;
      const localByte = cwToLocalByte[cw];
      const eqs = [];
      const baseBit = cw * 8;
      for (let k = 0; k < 8; k++) {
        const modIdx = dataBitModules[baseBit + k];
        let want = -1;
        if (overlay.bakedDark.has(modIdx)) want = 1;
        else if (overlay.cleared.has(modIdx)) want = 0;
        if (want === -1) continue;

        const x = modIdx % size;
        const y = Math.floor(modIdx / size);
        const curVal = (baseCW[localByte] >>> (7 - k)) & 1;
        const baseRhs = want ^ curVal;
        const coeffRow = new Uint32Array(numWords);
        const shift = 7 - k;
        for (let f = 0; f < numFree; f++) {
          if ((freeVars[f].vec[localByte] >>> shift) & 1) {
            bitsetSet(coeffRow, f);
          }
        }
        eqs.push({ x, y, baseRhs, coeffRow });
      }
      if (eqs.length > 0) {
        cwTargets.push({ cw, eqs });
      }
    }

    if (cwTargets.length === 0) {
      blockPlans[b] = null;
      continue;
    }

    cwTargets.sort((a, c) => a.eqs.length - c.eqs.length || a.cw - c.cw);
    blockPlans[b] = { freeVars, numFree, numWords, cwTargets };
  }

  return hasAnyFree ? blockPlans : null;
}

function solvePaddingForMask(baseDataBytes, mask, blockInfo, paddingPlans) {
  const { numBlocks, blockDataOffsets } = blockInfo;
  const solvedData = baseDataBytes.slice();

  for (let b = 0; b < numBlocks; b++) {
    const plan = paddingPlans[b];
    if (!plan) continue;
    const { freeVars, numFree, numWords, cwTargets } = plan;
    const basis = new Array(numFree).fill(null);

    for (const target of cwTargets) {
      const tempPivots = [];
      const tempRows = new Map();
      let consistent = true;

      for (let e = 0; e < target.eqs.length; e++) {
        const eq = target.eqs[e];
        const r = eq.coeffRow.slice();
        const rhs = eq.baseRhs ^ (maskInvert(mask, eq.x, eq.y) ? 1 : 0);
        if (rhs !== 0) bitsetSet(r, numFree);

        let pivot = -1;
        for (let w = 0; w < numWords; w++) {
          while (true) {
            const word = r[w];
            if (word === 0) break;
            const p = (w << 5) + (31 - Math.clz32(word & -word));
            if (p >= numFree) break;
            const bRow = basis[p] || tempRows.get(p);
            if (bRow) {
              for (let k = w; k < numWords; k++) r[k] ^= bRow[k];
            } else {
              pivot = p;
              break;
            }
          }
          if (pivot !== -1) break;
        }
        if (pivot === -1) {
          if (bitsetGet(r, numFree)) {
            consistent = false;
            break;
          }
          continue;
        }
        tempPivots.push(pivot);
        tempRows.set(pivot, r);
      }

      if (consistent) {
        for (const p of tempPivots) {
          basis[p] = tempRows.get(p);
        }
      }
    }

    const sol = new Uint8Array(numFree);
    for (let p = numFree - 1; p >= 0; p--) {
      const row = basis[p];
      if (!row) continue;
      let val = bitsetGet(row, numFree) ? 1 : 0;
      const startWord = (p + 1) >>> 5;
      for (let w = startWord; w < numWords; w++) {
        let word = row[w];
        if (w === startWord) {
          const skip = (p + 1) & 31;
          if (skip > 0) word &= (~0 << skip) >>> 0;
        }
        while (word !== 0) {
          const j = (w << 5) + (31 - Math.clz32(word & -word));
          if (j >= numFree) break;
          if (sol[j]) val ^= 1;
          word &= word - 1;
        }
      }
      sol[p] = val;
    }

    const offset = blockDataOffsets[b];
    for (let f = 0; f < numFree; f++) {
      if (sol[f]) {
        solvedData[offset + freeVars[f].lb] ^= 1 << (7 - freeVars[f].bit);
      }
    }
  }

  return solvedData;
}

function buildDataBitLayout(size, roles, rawCodewords) {
  const bitCount = rawCodewords * 8;
  const moduleIndices = new Int32Array(bitCount);
  let bitIndex = 0;
  for (let right = size - 1; right >= 1; right -= 2) {
    if (right === 6) right = 5;
    for (let vert = 0; vert < size; vert++) {
      for (let j = 0; j < 2; j++) {
        const x = right - j;
        const upward = ((right + 1) & 2) === 0;
        const y = upward ? size - 1 - vert : vert;
        const idx = y * size + x;
        if (roles[idx] === ModuleRole.DATA && bitIndex < bitCount) {
          moduleIndices[bitIndex++] = idx;
        }
      }
    }
  }
  return moduleIndices;
}

function evaluateCandidateReedSolomonBudget(modules, overlay, blockInfo, dataBitModules) {
  const { numBlocks, rawCodewords, maxCorrectablePerBlock, cwToBlock } = blockInfo;
  const blockErrors = new Array(numBlocks).fill(0);
  let totalCorruptedCodewords = 0;

  if (overlay && (overlay.bakedDark.size > 0 || overlay.cleared.size > 0)) {
    for (let cw = 0; cw < rawCodewords; cw++) {
      let corrupted = false;
      const baseBit = cw * 8;
      for (let b = 0; b < 8; b++) {
        const idx = dataBitModules[baseBit + b];
        const orig = modules[idx];
        const eff = overlay.bakedDark.has(idx) ? 1 : overlay.cleared.has(idx) ? 0 : orig;
        if (eff !== orig) {
          corrupted = true;
          break;
        }
      }
      if (corrupted) {
        blockErrors[cwToBlock[cw]]++;
        totalCorruptedCodewords++;
      }
    }
  }

  let maxBlockErrors = 0;
  for (let i = 0; i < numBlocks; i++) {
    if (blockErrors[i] > maxBlockErrors) maxBlockErrors = blockErrors[i];
  }

  return {
    numBlocks,
    maxCorrectablePerBlock,
    blockErrors,
    maxBlockErrors,
    totalCorruptedCodewords,
    totalCodewords: rawCodewords,
    utilization: maxBlockErrors / Math.max(maxCorrectablePerBlock, 1),
    isDecodable: maxBlockErrors <= maxCorrectablePerBlock,
  };
}

export function evaluateReedSolomonBudget(matrix, overlay) {
  const ecl = ErrorCorrectionLevel[matrix.errorCorrection] || ErrorCorrectionLevel.M;
  const blockInfo = buildInterleavedCodewordBlockMap(matrix.version, ecl);
  const dataBitModules = buildDataBitLayout(matrix.size, matrix.roles, blockInfo.rawCodewords);
  return evaluateCandidateReedSolomonBudget(matrix.modules, overlay, blockInfo, dataBitModules);
}

function finderPenaltyCountPatterns(h) {
  const n = h[1];
  if (n <= 0) return 0;
  const core = h[2] === n && h[3] === n * 3 && h[4] === n && h[5] === n;
  return (core && h[0] >= n * 4 && h[6] >= n ? 1 : 0) + (core && h[6] >= n * 4 && h[0] >= n ? 1 : 0);
}

function finderPenaltyAddHistory(currentRunLength, size, history) {
  let len = currentRunLength;
  if (history[0] === 0) len += size;
  history.pop();
  history.unshift(len);
}

function finderPenaltyTerminateAndCount(currentRunColor, currentRunLength, size, history) {
  let len = currentRunLength;
  if (currentRunColor) {
    finderPenaltyAddHistory(len, size, history);
    len = 0;
  }
  len += size;
  finderPenaltyAddHistory(len, size, history);
  return finderPenaltyCountPatterns(history);
}

function penaltyScore(modules, size) {
  let result = 0;

  for (let y = 0; y < size; y++) {
    let runColor = 0;
    let runX = 0;
    const history = [0, 0, 0, 0, 0, 0, 0];
    for (let x = 0; x < size; x++) {
      const color = modules[y * size + x];
      if (color === runColor) {
        runX++;
        if (runX === 5) result += 3;
        else if (runX > 5) result += 1;
      } else {
        finderPenaltyAddHistory(runX, size, history);
        if (!runColor) result += finderPenaltyCountPatterns(history) * 40;
        runColor = color;
        runX = 1;
      }
    }
    result += finderPenaltyTerminateAndCount(runColor, runX, size, history) * 40;
  }

  for (let x = 0; x < size; x++) {
    let runColor = 0;
    let runY = 0;
    const history = [0, 0, 0, 0, 0, 0, 0];
    for (let y = 0; y < size; y++) {
      const color = modules[y * size + x];
      if (color === runColor) {
        runY++;
        if (runY === 5) result += 3;
        else if (runY > 5) result += 1;
      } else {
        finderPenaltyAddHistory(runY, size, history);
        if (!runColor) result += finderPenaltyCountPatterns(history) * 40;
        runColor = color;
        runY = 1;
      }
    }
    result += finderPenaltyTerminateAndCount(runColor, runY, size, history) * 40;
  }

  for (let y = 0; y < size - 1; y++) {
    for (let x = 0; x < size - 1; x++) {
      const color = modules[y * size + x];
      if (
        color === modules[y * size + x + 1] &&
        color === modules[(y + 1) * size + x] &&
        color === modules[(y + 1) * size + x + 1]
      ) {
        result += 3;
      }
    }
  }

  let darkCount = 0;
  for (let i = 0; i < modules.length; i++) darkCount += modules[i];
  const total = size * size;
  const k = Math.floor((Math.abs(darkCount * 20 - total * 10) + total - 1) / total) - 1;
  result += Math.max(k, 0) * 10;

  return result;
}

export function centerCutout(size, badgeFraction, aspectRatio = 1.0, { allowFinderCorners = false } = {}) {
  if (!badgeFraction || badgeFraction <= 0) return null;
  const clampedAspect = Math.min(
    Math.max(Number.isFinite(aspectRatio) && aspectRatio > 0 ? aspectRatio : 1.0, 0.35),
    3.2
  );
  const areaBudget = Math.pow(size * badgeFraction, 2);

  let targetW = Math.sqrt(areaBudget * clampedAspect);
  let targetH = Math.sqrt(areaBudget / clampedAspect);

  const center = Math.floor(size / 2);
  const strictMaxSpan = Math.max(0, size - 18);
  const relaxedMaxSpan = Math.max(0, size - 14);

  let maxW = allowFinderCorners ? relaxedMaxSpan : strictMaxSpan;
  let maxH = allowFinderCorners ? relaxedMaxSpan : strictMaxSpan;
  if (!allowFinderCorners) {
    if (clampedAspect > 1.05) {
      maxW = relaxedMaxSpan;
    } else if (clampedAspect < 0.95) {
      maxH = relaxedMaxSpan;
    }
  }

  if (maxW > 0 && targetW > maxW) {
    const s = maxW / targetW;
    targetW *= s;
    targetH *= s;
  }
  if (maxH > 0 && targetH > maxH) {
    const s = maxH / targetH;
    targetW *= s;
    targetH *= s;
  }

  const toOddSpan = (value, limit) => {
    const rounded = Math.max(3, Math.round(value));
    const odd = rounded % 2 === 0 ? rounded + 1 : rounded;
    const oddLimit = limit % 2 === 0 ? limit - 1 : limit;
    return Math.min(odd, oddLimit);
  };

  const spanW = toOddSpan(targetW, maxW);
  const spanH = toOddSpan(targetH, maxH);
  if (spanW < 3 || spanH < 3) return null;

  const halfW = Math.floor(spanW / 2);
  const halfH = Math.floor(spanH / 2);
  const minX = center - halfW;
  const maxX = center + halfW;
  const minY = center - halfH;
  const maxY = center + halfH;

  if (minX < 7 || maxX > size - 8 || minY < 7 || maxY > size - 8) return null;
  if (!allowFinderCorners) {
    const clearsVerticalFinders = minY >= 9 && maxY <= size - 9;
    const clearsHorizontalFinders = minX >= 9 && maxX <= size - 9;
    if (!clearsVerticalFinders && !clearsHorizontalFinders) return null;
  }

  return { minX, maxX, minY, maxY, width: spanW, height: spanH };
}

export function centerCutoutRange(size, badgeFraction) {
  const rect = centerCutout(size, badgeFraction, 1.0);
  return rect ? { min: rect.minX, max: rect.maxX } : null;
}

export function encodeQR(
  text,
  errorCorrectionKey = 'M',
  { boostEcl = false, minVersion = 1, bakedOverlayForMatrix = null } = {}
) {
  if (!text || text.length === 0) {
    throw new Error('Enter some content to generate a QR code.');
  }

  const baseEcl = ErrorCorrectionLevel[errorCorrectionKey] || ErrorCorrectionLevel.M;
  const mode = selectMode(text);
  const segment = encodeSegment(text, mode);

  const clampedMin = Math.min(Math.max(minVersion, 1), 40);
  let version = null;
  for (let v = clampedMin; v <= 40; v++) {
    const capBits = dataCodewordsCount(v, baseEcl.id) * 8;
    const reqBits = 4 + charCountBitWidth(mode, v) + segment.bits.length;
    if (reqBits <= capBits) {
      version = v;
      break;
    }
  }
  if (version === null) {
    throw new Error('This content exceeds the maximum QR code capacity for the selected error correction level.');
  }

  let effectiveEcl = baseEcl;
  if (boostEcl) {
    for (const candidateKey of ['M', 'Q', 'H']) {
      const candidate = ErrorCorrectionLevel[candidateKey];
      if (candidate.tableIndex > effectiveEcl.tableIndex) {
        const capBits = dataCodewordsCount(version, candidate.id) * 8;
        const reqBits = 4 + charCountBitWidth(mode, version) + segment.bits.length;
        if (reqBits <= capBits) {
          effectiveEcl = candidate;
        }
      }
    }
  }

  const dataCapacityBytes = dataCodewordsCount(version, effectiveEcl.id);
  const dataCapacityBits = dataCapacityBytes * 8;
  const bits = [];
  appendBits(bits, MODE_INFO[mode].indicator, 4);
  appendBits(bits, segment.charCount, charCountBitWidth(mode, version));
  for (const b of segment.bits) bits.push(b);

  const termBits = Math.min(4, dataCapacityBits - bits.length);
  appendBits(bits, 0, termBits);
  const padZeroBits = (8 - (bits.length % 8)) % 8;
  appendBits(bits, 0, padZeroBits);
  const usedDataBytes = bits.length / 8;

  let padByte = 0xec;
  while (bits.length < dataCapacityBits) {
    appendBits(bits, padByte, 8);
    padByte = padByte === 0xec ? 0x11 : 0xec;
  }

  const dataBytes = new Uint8Array(dataCapacityBytes);
  for (let i = 0; i < bits.length; i++) {
    if (bits[i]) {
      dataBytes[i >>> 3] |= 1 << (7 - (i & 7));
    }
  }

  const size = version * 4 + 17;
  const functionModules = new Uint8Array(size * size);
  const isFunction = new Uint8Array(size * size);
  const roles = new Uint8Array(size * size);

  drawFunctionPatterns(version, size, effectiveEcl, functionModules, isFunction, roles);

  const allCodewords = addEccAndInterleave(dataBytes, version, effectiveEcl);
  const baseModules = functionModules.slice();
  drawCodewords(allCodewords, size, isFunction, baseModules);

  let bakedOverlay = null;
  let blockInfo = null;
  let dataBitModules = null;
  let paddingBasis = null;
  if (typeof bakedOverlayForMatrix === 'function') {
    const previewMatrix = makeMatrixObject(version, size, effectiveEcl.id, 0, mode, baseModules, roles);
    bakedOverlay = bakedOverlayForMatrix(previewMatrix);
    if (bakedOverlay && (bakedOverlay.bakedDark.size > 0 || bakedOverlay.cleared.size > 0)) {
      blockInfo = buildInterleavedCodewordBlockMap(version, effectiveEcl);
      dataBitModules = buildDataBitLayout(size, roles, blockInfo.rawCodewords);
      if (usedDataBytes < dataCapacityBytes) {
        paddingBasis = precomputePaddingBasis(dataBytes, usedDataBytes, size, bakedOverlay, blockInfo, dataBitModules);
      }
    }
  }

  let bestMask = 0;
  let bestMaxBlockErrors = Infinity;
  let bestTotalErrors = Infinity;
  let bestPenalty = Infinity;
  let bestModules = baseModules;

  for (let mask = 0; mask < 8; mask++) {
    let candidate;
    if (paddingBasis && blockInfo && dataBitModules && bakedOverlay) {
      const solvedData = solvePaddingForMask(dataBytes, mask, blockInfo, paddingBasis);
      const solvedCodewords = addEccAndInterleave(solvedData, version, effectiveEcl);
      candidate = functionModules.slice();
      drawCodewords(solvedCodewords, size, isFunction, candidate);
    } else {
      candidate = baseModules.slice();
    }
    applyMask(mask, size, isFunction, candidate);
    drawFormatBits(effectiveEcl, mask, size, candidate, isFunction, roles);
    const penalty = penaltyScore(candidate, size);

    if (blockInfo && dataBitModules && bakedOverlay) {
      const budget = evaluateCandidateReedSolomonBudget(candidate, bakedOverlay, blockInfo, dataBitModules);
      if (
        budget.maxBlockErrors < bestMaxBlockErrors ||
        (budget.maxBlockErrors === bestMaxBlockErrors && budget.totalCorruptedCodewords < bestTotalErrors) ||
        (budget.maxBlockErrors === bestMaxBlockErrors &&
          budget.totalCorruptedCodewords === bestTotalErrors &&
          penalty < bestPenalty)
      ) {
        bestMaxBlockErrors = budget.maxBlockErrors;
        bestTotalErrors = budget.totalCorruptedCodewords;
        bestPenalty = penalty;
        bestMask = mask;
        bestModules = candidate;
      }
    } else if (penalty < bestPenalty) {
      bestPenalty = penalty;
      bestMask = mask;
      bestModules = candidate;
    }
  }

  return makeMatrixObject(version, size, effectiveEcl.id, bestMask, mode, bestModules, roles);
}

/**
 * Automatically selects the best (version, errorCorrection, mask, GF(2) padding) for a baked-in logo.
 * Evaluates H/Q/M/L at the base version (default minVersion 6, which has no center alignment pattern);
 * when headroom is tight (> 78% RS utilization) or undecodable, steps up to open-center higher versions
 * (v14, then v20) so large 50–75% baked logos gain abundant Block-0 padding bits and spare RS margin.
 */
export function encodeForBakedLogo(
  text,
  bakedOverlayForMatrix,
  { minVersion = 6, tightUtilizationThreshold = 0.78 } = {}
) {
  const rankBetter = (cand, best) => {
    if (!best) return true;
    if (cand.budget.isDecodable !== best.budget.isDecodable) return cand.budget.isDecodable;
    if (cand.spareRatio > best.spareRatio + 1e-9) return true;
    if (Math.abs(cand.spareRatio - best.spareRatio) <= 1e-9) {
      if (cand.spare !== best.spare) return cand.spare > best.spare;
      if (cand.budget.totalCorruptedCodewords !== best.budget.totalCorruptedCodewords) {
        return cand.budget.totalCorruptedCodewords < best.budget.totalCorruptedCodewords;
      }
      return cand.eclOrder > best.eclOrder;
    }
    return false;
  };

  const overlayCache = new Map();
  const cachedOverlay = (preview) => {
    if (overlayCache.has(preview.size)) return overlayCache.get(preview.size);
    const ov = bakedOverlayForMatrix(preview);
    overlayCache.set(preview.size, ov);
    return ov;
  };

  const evaluateAtMinVersion = (targetMinVersion) => {
    let best = null;
    const eclKeys = ['H', 'Q', 'M', 'L'];
    for (let idx = 0; idx < eclKeys.length; idx++) {
      const eclKey = eclKeys[idx];
      let usedOverlay = null;
      let matrix;
      try {
        matrix = encodeQR(text, eclKey, {
          minVersion: targetMinVersion,
          bakedOverlayForMatrix: (preview) => {
            usedOverlay = cachedOverlay(preview);
            return usedOverlay;
          },
        });
      } catch {
        continue;
      }
      const budget = evaluateReedSolomonBudget(matrix, usedOverlay);
      const spare = budget.maxCorrectablePerBlock - budget.maxBlockErrors;
      const avgBlockLen = budget.totalCodewords / Math.max(budget.numBlocks, 1);
      const spareRatio = spare / Math.max(avgBlockLen, 1);
      const cand = {
        matrix,
        overlay: usedOverlay,
        budget,
        spare,
        spareRatio,
        eclOrder: eclKeys.length - idx,
      };
      if (rankBetter(cand, best)) {
        best = cand;
      }
    }
    return best;
  };

  let best = evaluateAtMinVersion(minVersion);
  if (!best) {
    // Re-throw the underlying capacity/empty error cleanly
    encodeQR(text, 'L', { minVersion });
  }

  for (const stepVersion of [14, 20]) {
    if (best.budget.isDecodable && best.budget.utilization <= tightUtilizationThreshold) {
      break;
    }
    const nextMin = Math.max(stepVersion, best.matrix.version + 1);
    if (nextMin > 40) break;
    const stepped = evaluateAtMinVersion(nextMin);
    if (stepped && rankBetter(stepped, best)) {
      best = stepped;
    }
  }

  return { matrix: best.matrix, overlay: best.overlay, rsBudget: best.budget };
}

function makeMatrixObject(version, size, errorCorrection, mask, mode, modules, roles) {
  return {
    version,
    size,
    errorCorrection,
    mask,
    mode,
    modules,
    roles,
    isDark(x, y) {
      if (x < 0 || x >= size || y < 0 || y >= size) return false;
      return modules[y * size + x] === 1;
    },
    role(x, y) {
      if (x < 0 || x >= size || y < 0 || y >= size) return ModuleRole.SEPARATOR;
      return roles[y * size + x];
    },
    finderOrigins: [
      { x: 0, y: 0 },
      { x: size - 7, y: 0 },
      { x: 0, y: size - 7 },
    ],
  };
}
