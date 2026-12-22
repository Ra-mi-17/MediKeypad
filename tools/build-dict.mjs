// MediKeypad 辞書ビルダー
//   node tools/build-dict.mjs [--src <展開済みソースのフォルダ>] [--out shared/dict/medikeypad.dic]
// 公開辞書（固定コミット）をダウンロードし、両OS共通の mmap 用バイナリ1本にまとめる。
// 形式は shared/core/dictionary.h を参照。
import fs from 'node:fs';
import path from 'node:path';
import zlib from 'node:zlib';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const arg = (k, d) => { const i = process.argv.indexOf(k); return i > 0 ? process.argv[i + 1] : d; };
const SRC = path.resolve(arg('--src', path.join(ROOT, 'build', 'dict-src')));
const OUT = path.resolve(arg('--out', path.join(ROOT, 'shared', 'dict', 'medikeypad.dic')));
const EXTRA = path.join(ROOT, 'shared', 'dict-src');

const MOZC = 'https://raw.githubusercontent.com/google/mozc/4589163b6bef76d629775c1144aec463329e68a7/src/data';
const MST = 'https://raw.githubusercontent.com/medi-ikkandou/mst-medical-ime-dict/8ce0ac6d3a0399d778d3fc06aa6cef8051c520be/mozc';
const MST_FILES = ['aliases', 'nursing', 'care', 'procedures', 'exams', 'surgery', 'adverse_reactions', 'diseases', 'medicines', 'abbreviations', 'generic_names'];
const files = {
  'connection_single_column.txt': `${MOZC}/dictionary_oss/connection_single_column.txt`,
  'id.def': `${MOZC}/dictionary_oss/id.def`,
  'emoji_data.tsv': `${MOZC}/emoji/emoji_data.tsv`,
  'emoticon.tsv': `${MOZC}/emoticon/emoticon.tsv`,
  'symbol.tsv': `${MOZC}/symbol/symbol.tsv`,
  'single_kanji.tsv': `${MOZC}/single_kanji/single_kanji.tsv`,
  'manbyo.txt': 'https://raw.githubusercontent.com/yagays/manbyo-sudachi/master/manbyo20190704_sabc_dic.txt',
  'emoji-test.txt': 'https://unicode.org/Public/emoji/latest/emoji-test.txt',
  'en.gz': 'base64:https://android.googlesource.com/platform/packages/inputmethods/LatinIME/+/refs/heads/main/dictionaries/en_US_wordlist.combined.gz?format=TEXT',
};
for (let i = 0; i < 10; i++) files[`dictionary0${i}.txt`] = `${MOZC}/dictionary_oss/dictionary0${i}.txt`;
for (const f of MST_FILES) files[`mst/${f}.txt`] = `${MST}/${f}-mozc.txt`;

async function fetchAll() {
  const missing = Object.entries(files).filter(([n]) => !fs.existsSync(path.join(SRC, n)));
  await Promise.all(missing.map(async ([n, u]) => {
    const b64 = u.startsWith('base64:');
    const r = await fetch(b64 ? u.slice(7) : u);
    if (!r.ok) throw new Error(`${r.status} ${u}`);
    let buf = Buffer.from(await r.arrayBuffer());
    if (b64) buf = Buffer.from(buf.toString('latin1'), 'base64');
    fs.mkdirSync(path.dirname(path.join(SRC, n)), { recursive: true });
    fs.writeFileSync(path.join(SRC, n), buf);
  }));
}
const read = n => fs.readFileSync(path.join(SRC, n), 'utf8');
const lines = s => s.split(/\r?\n/).filter(l => l && !l.startsWith('#'));

await fetchAll();

// ---- 品詞 -------------------------------------------------------------
const POS = { noun: 1851, sahen: 1841 };
const idNames = [];
for (const l of read('id.def').split('\n')) { const m = l.match(/^(\d+) (.*)$/); if (m) idNames[+m[1]] = m[2]; }
const nIds = idNames.length;
if (!idNames[POS.noun].startsWith('名詞,一般,*') || !idNames[POS.sahen].startsWith('名詞,サ変接続,*')) throw new Error('POS id がずれています');
const findId = p => { const i = idNames.findIndex(x => x.startsWith(p)); if (i < 0) throw new Error(p); return i; };
// 0: 自立語 1: 付属語(前の語につながる) 2: 接頭辞(次の語とつながる)
const posClass = idNames.map(n => {
  if (/^(助詞|助動詞|その他|フィラー)/.test(n)) return 1;
  if (/^(動詞|形容詞|名詞),(非自立|接尾)/.test(n)) return 1;
  if (/^名詞,(特殊|接続詞的|動詞非自立的)/.test(n)) return 1;
  if (/^記号/.test(n)) return 1;
  if (/^接頭詞/.test(n)) return 2;
  return 0;
});

// ---- 読みの正規化 ------------------------------------------------------
const kata2hira = s => s.replace(/[ァ-ヶ]/g, c => String.fromCharCode(c.charCodeAt(0) - 0x60));
const normReading = s => kata2hira(s.normalize('NFKC')).toLowerCase().replace(/[‐−–—]/g, '-').replace(/[゛゜\s]/g, '');
const okReading = r => r.length > 0 && r.length <= 40 && /^[ぁ-ゖー・!-~、。「」〜…※→←↑↓○×△□☆★〒々〆α-ωΑ-Ω]+$/.test(r);
// 1バイト/文字: ASCIIはそのまま、ひらがなは0x80〜、残りは記号表
const SYM = 'ー・、。「」〜…※→←↑↓○×△□☆★〒々〆';
const enc = new Map();
for (let c = 0x21; c < 0x7f; c++) enc.set(String.fromCharCode(c), c);
for (let c = 0x3041; c <= 0x3096; c++) enc.set(String.fromCharCode(c), 0x80 + c - 0x3041);
[...SYM].forEach((c, i) => enc.set(c, 0xd6 + i));
const encode = r => { const o = []; for (const c of r) { const b = enc.get(c); if (b === undefined) return null; o.push(b); } return Buffer.from(o).toString('latin1'); };

// ---- エントリの収集 ----------------------------------------------------
const F = { NORMAL: 0, MED: 1, SYMBOL: 2, KANJI: 3 };
const dict = new Map(); // key -> Map(surface -> [lid, rid, cost, flag])
let dropped = 0;
// 変体仮名・私用領域・ごく新しい漢字は、多くの端末に字形がなく「?」になるため入れない
const NO_GLYPH = /[\u{1AFF0}-\u{1B16F}\u{E000}-\u{F8FF}\u{2A700}-\u{2EBEF}\u{30000}-\u{3FFFF}\u{F0000}-\u{10FFFF}]/u;
const noGlyph = new Map();
function add(reading, surface, lid, rid, cost, flag) {
  if (NO_GLYPH.test(surface)) { const c = surface.match(NO_GLYPH)[0].codePointAt(0) >> 12; noGlyph.set(c, (noGlyph.get(c) ?? 0) + 1); dropped++; return; }
  const key = encode(reading);
  if (!key || !surface || Buffer.byteLength(surface) > 240) { dropped++; return; }
  let m = dict.get(key); if (!m) dict.set(key, m = new Map());
  cost = Math.max(0, Math.min(16383, Math.round(cost)));
  const list = m.get(surface);
  if (!list) { m.set(surface, [[lid, rid, cost, flag]]); return; }
  if (flag === F.MED) {
    // 一般辞書にもある医学用語: コストを下げて医学フラグを立てる
    let b = list[0]; for (const e of list) if (e[2] < b[2]) b = e;
    b[2] = Math.min(b[2], cost); b[3] = F.MED; return;
  }
  if (flag !== F.NORMAL) return;
  for (const e of list) if (e[0] === lid && e[1] === rid) { e[2] = Math.min(e[2], cost); return; }
  list.push([lid, rid, cost, flag]);
}

const sahen = new Set();
for (let i = 0; i < 10; i++) for (const l of read(`dictionary0${i}.txt`).split('\n')) {
  const [r, a, b, c, s] = l.split('\t'); if (!s) continue;
  if (+a === POS.sahen && s.length === 2) sahen.add(s);
  const nr = normReading(r); if (okReading(nr)) add(nr, s, +a, +b, +c, F.NORMAL);
}
const general = dict.size;

// 医学用語の基本コスト。短い読みは一般語と衝突しやすいので高め
const medCost = r => ({ 1: 9500, 2: 7800, 3: 6700, 4: 6000, 5: 5700 }[r.length] ?? 5500);
const toHalf = s => s.replace(/[Ａ-Ｚａ-ｚ０-９．，（）／％＋－]/g, c => String.fromCharCode(c.charCodeAt(0) - 0xfee0));
const LETTER = { a: 'えー', b: 'びー', c: 'しー', d: 'でぃー', e: 'いー', f: 'えふ', g: 'じー', h: 'えいち', i: 'あい', j: 'じぇい', k: 'けー', l: 'える', m: 'えむ', n: 'えぬ', o: 'おー', p: 'ぴー', q: 'きゅー', r: 'あーる', s: 'えす', t: 'てぃー', u: 'ゆー', v: 'ぶい', w: 'だぶりゅー', x: 'えっくす', y: 'わい', z: 'ぜっと' };
const DIGIT = { 1: 'いち', 2: 'に', 3: 'さん', 4: 'よん', 5: 'ご', 6: 'ろく', 7: 'なな', 8: 'はち', 9: 'きゅう', 10: 'じゅう' };
const enWords = new Map();
function kanaVariants(r) {
  if (!/[a-z0-9]/.test(r) || !/[ぁ-ゖ]/.test(r)) return [];
  const v = r.replace(/(?<![\d.])(10|[1-9])(?![\d.])/g, d => DIGIT[d]).replace(/[a-z]+/g, w => w.length <= 5 ? [...w].map(c => LETTER[c]).join('') : w);
  return v !== r && !/[a-z0-9]/.test(v) ? [v] : [];
}
function addMed(reading, surface, extra = 0, { full = false } = {}) {
  const r = normReading(reading); if (!okReading(r)) { dropped++; return; }
  const half = toHalf(surface).trim();
  if ((half.match(/\(/g) || []).length !== (half.match(/\)/g) || []).length || /^[.,)\]]/.test(half)) { dropped++; return; }
  const rid = half.length > 2 && sahen.has(half.slice(-2)) ? POS.sahen : POS.noun;
  for (const [k, v] of [[r, 0], ...kanaVariants(r).map(x => [x, 200])]) {
    add(k, half, POS.noun, rid, medCost(k) + extra + v, F.MED);
    if (full && half !== surface) add(k, surface, POS.noun, rid, medCost(k) + extra + v + 900, F.MED);
  }
}
function enTerm(s) { for (const w of s.split(/[^A-Za-z'-]+/)) if (w.length >= 3 && !/^[-']|[-']$/.test(w)) { const k = /^[A-Z][a-z]+$/.test(w) ? w.toLowerCase() : w; enWords.set(k, Math.max(enWords.get(k) ?? 0, 60)); } }

const stats = {};
for (const f of MST_FILES) {
  let n = 0;
  for (const l of lines(read(`mst/${f}.txt`))) {
    const [r, s] = l.split('\t'); if (!s) continue; n++;
    const latin = !/[^\x00-\x7f]/.test(s);
    if (latin && f !== 'medicines' && f !== 'generic_names') enTerm(s);
    if (f === 'medicines' && latin && /^[A-Z0-9 .,()\/%-]+$/.test(s) && s.length > 4) continue; // 販売名の英字大文字表記は候補を埋めるだけ
    const extra = { aliases: 0, abbreviations: 200, medicines: 500, generic_names: 2500 }[f] ?? 0;
    addMed(r, s, extra + (latin ? 2200 : 0), { full: f === 'diseases' });
  }
  stats[f] = n;
}
let nm = 0;
for (const l of read('manbyo.txt').split('\n')) {
  const c = l.split(','); if (c.length < 13) continue;
  const s = c[4], r = normReading(c[11] || '');
  if (!r || !/^[ぁ-ゖーa-z0-9]+$/.test(r)) continue;
  const kanji = (s.match(/[一-龠]/g) || []).length;
  if (kanji > r.length || r.length > s.length * 5 + 2) continue; // 読みの破損を除外
  if (/[!-\/:-@]/.test(s)) continue;
  // 「朝胸痛(きょうつう)」のように読みが欠けた語: 同じ読みの既存語を含むなら捨てる
  const same = dict.get(encode(r));
  if (same && !same.has(s) && [...same.keys()].some(x => x.length > 1 && x.length < s.length && s.includes(x))) { dropped++; continue; }
  addMed(r, s, 700); nm++;
}
stats.manbyo = nm;

// 本プロジェクトで書き起こした補完語彙
let nx = 0, missing = 0;
for (const f of fs.readdirSync(EXTRA).filter(f => f.endsWith('.tsv')).sort()) {
  for (const l of lines(fs.readFileSync(path.join(EXTRA, f), 'utf8'))) {
    const [r, ss, en] = l.split('\t'); if (!ss) throw new Error(`${f}: ${l}`);
    for (const [i, s] of ss.split('/').entries()) {
      const k = encode(normReading(r)); if (!k) throw new Error(`読みが不正: ${f}: ${l}`);
      if (!dict.get(k)?.has(s)) missing++;
      if (/^[\x20-\x7e]+$/.test(s)) enTerm(s);
      addMed(r, s, -300 + i * 150); nx++;
    }
    if (en) enTerm(en);
  }
}
stats.extra = `${nx} (他辞書に無い語 ${missing})`;

for (const l of lines(fs.readFileSync(path.join(EXTRA, 'priority.txt'), 'utf8'))) {
  const [r, s, c] = l.split('\t'), k = encode(normReading(r)); // 医学フラグ分の補正を見込まず、最終コストに合わせる
  const e = dict.get(k)?.get(s); const med = e?.some(x => x[3] === F.MED);
  if (!e) add(normReading(r), s, POS.noun, POS.noun, +c, F.NORMAL);
  else { let b = e[0]; for (const x of e) if (x[2] < b[2]) b = x; b[2] = Math.min(b[2], +c + (med ? 900 : 0)); }
}

// 記号・絵文字・顔文字・単漢字
const symId = findId('記号,一般');
for (const l of lines(read('symbol.tsv')).slice(1)) {
  const [, ch, rs] = l.split('\t'); if (!ch || !rs) continue;
  rs.split(' ').forEach(r => { r = normReading(r); if (okReading(r) && r !== ch) add(r, ch, symId, symId, 9000, F.SYMBOL); });
}
for (const l of lines(read('emoji_data.tsv'))) {
  const c = l.split('\t'); if (!c[1] || !c[2]) continue;
  c[2].split(' ').forEach(r => { r = normReading(r); if (okReading(r) && r.length > 1) add(r, c[1], symId, symId, 9800, F.SYMBOL); });
}
for (const l of lines(read('emoticon.tsv')).slice(1)) {
  const [s, rs] = l.split('\t'); if (!rs) continue;
  rs.split(' ').forEach(r => { r = normReading(r); if (okReading(r) && r.length > 1) add(r, s, symId, symId, 11000, F.SYMBOL); });
}
for (const l of lines(read('single_kanji.tsv'))) {
  const [r, ks] = l.split('\t'); if (!ks || !okReading(normReading(r))) continue;
  [...ks].forEach((k, i) => { if (!/[\uFE00-\uFE0F]/.test(k)) add(normReading(r), k, POS.noun, POS.noun, 12000 + Math.min(i * 10, 4000), F.KANJI); });
}

// ---- 英語 --------------------------------------------------------------
const en = new Map(); // 表記 -> [頻度, 医学]
for (const l of zlib.gunzipSync(fs.readFileSync(path.join(SRC, 'en.gz'))).toString('utf8').split('\n')) {
  const m = l.match(/^ word=([^,]+),f=(\d+),flags=([^,]*)/); if (!m) continue;
  if (/offensive/.test(m[3]) || +m[2] < 15 || !/^[A-Za-z][A-Za-z'-]*$/.test(m[1])) continue;
  en.set(m[1], [+m[2], 0]);
}
for (const [w, f] of enWords) { const e = en.get(w); if (e) e[1] = 1; else en.set(w, [f, 1]); }

// ---- 書き出し ----------------------------------------------------------
const keys = [...dict.keys()].sort((a, b) => (a < b ? -1 : a > b ? 1 : 0));
const pairs = new Map(), pairList = [];
const pairOf = (l, r) => { const k = l * 65536 + r; let i = pairs.get(k); if (i === undefined) { pairs.set(k, i = pairList.length / 2); pairList.push(l, r); } return i; };
const pool = new Map(); let poolSize = 1; const poolBuf = [Buffer.from([0])];
const poolOf = s => { let o = pool.get(s); if (o === undefined) { pool.set(s, o = poolSize); const b = Buffer.from(s + '\0'); poolBuf.push(b); poolSize += b.length; } return o; };
const decodeKey = k => [...k].map(c => { const b = c.charCodeAt(0); return b < 0x80 ? c : b <= 0xd5 ? String.fromCharCode(0x3041 + b - 0x80) : SYM[b - 0xd6]; }).join('');
const hira2kata = s => s.replace(/[ぁ-ゖ]/g, c => String.fromCharCode(c.charCodeAt(0) + 0x60));

const rOff = new Uint32Array(keys.length + 1), eStart = new Uint32Array(keys.length + 1);
const ent = []; let rBytes = 0;
keys.forEach((k, i) => {
  rOff[i] = rBytes; rBytes += k.length; eStart[i] = ent.length / 3;
  const h = decodeKey(k), kk = hira2kata(h);
  const es = []; for (const [s, l] of dict.get(k)) for (const e of l) es.push([s, ...e]);
  es.sort((a, b) => a[3] - b[3]);
  for (const [s, l, r, c, f] of es) ent.push(s === h ? 0x80000000 : s === kk ? 0x40000000 : poolOf(s), pairOf(l, r), c | (f << 14));
});
rOff[keys.length] = rBytes; const nEnt = ent.length / 3; eStart[keys.length] = nEnt;
if (pairList.length / 2 > 65535) throw new Error('pair overflow');
if (pairList.some(p => p >= nIds)) throw new Error('品詞番号が範囲外');
for (let i = 0; i < nEnt; i++) if (ent[i * 3 + 1] >= pairList.length / 2) throw new Error('品詞ペア番号が範囲外');
const entBuf = Buffer.alloc(nEnt * 8);
for (let i = 0; i < nEnt; i++) { entBuf.writeUInt32LE(ent[i * 3], i * 8); entBuf.writeUInt16LE(ent[i * 3 + 1], i * 8 + 4); entBuf.writeUInt16LE(ent[i * 3 + 2], i * 8 + 6); }

const mat = read('connection_single_column.txt').split('\n'); const n = +mat[0];
if (n !== nIds) throw new Error(`matrix ${n} != ids ${nIds}`);
const matrix = new Uint16Array(n * n); for (let i = 0; i < n * n; i++) matrix[i] = +mat[i + 1];

const enKeys = [...en.keys()].map(w => [w.toLowerCase(), w]).sort((a, b) => (a[0] < b[0] ? -1 : a[0] > b[0] ? 1 : a[1] < b[1] ? -1 : 1));
const enOff = new Uint32Array(enKeys.length + 1), enInfo = Buffer.alloc(enKeys.length); const enBytes = []; let eb = 0;
enKeys.forEach(([, w], i) => { enOff[i] = eb; const b = Buffer.from(w, 'latin1'); enBytes.push(b); eb += b.length; const [f, m] = en.get(w); enInfo[i] = Math.min(127, f >> 1) | (m << 7); });
enOff[enKeys.length] = eb;

const meta = Uint32Array.from([n, keys.length, nEnt, pairList.length / 2, enKeys.length, POS.noun, POS.sahen,
  findId('名詞,数,アラビア数字'), findId('名詞,固有名詞,組織'), symId, findId('記号,読点,*,*,*,*,、'), findId('記号,句点,*,*,*,*,。'), findId('名詞,固有名詞,一般'), findId('名詞,固有名詞,人名,一般')]);
const u = a => Buffer.from(a.buffer, a.byteOffset, a.byteLength);
const sections = [u(meta), u(Uint16Array.from(pairList)), Buffer.from(posClass), u(matrix), u(rOff), Buffer.from(keys.join(''), 'latin1'), u(eStart), entBuf, Buffer.concat(poolBuf), u(enOff), Buffer.concat(enBytes), enInfo];
const head = Buffer.alloc(16 + sections.length * 8); head.write('MKD1', 0, 'latin1'); head.writeUInt32LE(1, 4); head.writeUInt32LE(sections.length, 8);
let off = (head.length + 15) & ~15; const out = [head, Buffer.alloc(off - head.length)];
sections.forEach((s, i) => { head.writeUInt32LE(off, 16 + i * 8); head.writeUInt32LE(s.length, 20 + i * 8); const pad = (16 - s.length % 16) % 16; out.push(s, Buffer.alloc(pad)); off += s.length + pad; });
fs.mkdirSync(path.dirname(OUT), { recursive: true });
const bin = Buffer.concat(out); fs.writeFileSync(OUT, bin);
console.log({ readings: keys.length, generalReadings: general, entries: nEnt, english: enKeys.length, dropped, bytes: bin.length, sections: sections.map(s => s.length), stats });
if (process.argv.includes('--gz')) { const gz = zlib.gzipSync(bin, { level: 9 }); fs.writeFileSync(OUT + '.gz', gz); console.log('gz', gz.length); }

// 絵文字パネル用データ（種別ごと・肌色違いは除く）
const cats = []; let cur = null;
for (const l of read('emoji-test.txt').split('\n')) {
  const g = l.match(/^# group: (.*)/); if (g) { cur = g[1] === 'Component' ? null : { name: g[1], items: [] }; if (cur) cats.push(cur); continue; }
  const m = l.match(/; fully-qualified\s+# (\S+) E(\d+\.\d+) (.*)/);
  if (m && cur && +m[2] <= 15 && !/skin tone/.test(m[3])) cur.items.push(m[1]);
}
const JA = { 'Smileys & Emotion': '顔', 'People & Body': '人', 'Animals & Nature': '自然', 'Food & Drink': '食べ物', 'Travel & Places': '旅行', Activities: '活動', Objects: '物', Symbols: '記号', Flags: '旗' };
fs.writeFileSync(path.join(ROOT, 'shared', 'data', 'emoji.json'), JSON.stringify(cats.map(c => ({ name: JA[c.name], icon: c.items[0], items: c.items }))));
console.log('字形なしで除外', Object.fromEntries([...noGlyph].map(([k, v]) => [k.toString(16) + '000', v])));
