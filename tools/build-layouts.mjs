// キー配列の生成: node tools/build-layouts.mjs → shared/data/layouts.json
// キー: x,y,w,h=格子上の位置 t=表示 o=入力文字 f=[左,上,右,下]のフリック a=機能 s=小さい添え字 c=トグル入力の並び k=種類(sp:機能キー ac:強調)
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');

const sp = (x, y, a, t, extra = {}) => ({ x, y, w: 1, h: 1, a, t, k: 'sp', ...extra });
const flickSides = (num) => [
  sp(0, 0, 'undo', '↶'), sp(0, 1, 'left', '←'), sp(0, 2, num ? 'main' : 'num', num ? '戻る' : '123'), sp(0, 3, 'mode', 'あA'),
  sp(4, 0, 'backspace', '⌫'), sp(4, 1, 'right', '→'), sp(4, 2, 'space', '空白'), sp(4, 3, 'enter', '改行', { k: 'ac' }),
];
const grid = keys => keys.map((k, i) => ({ x: 1 + i % 3, y: Math.floor(i / 3), w: 1, h: 1, ...k }));
const ja = (t, f, c) => ({ t, f: f.map(x => x || ''), c });

const ja_flick = { cols: 5, rows: 4, flick: true, keys: [...flickSides(false), ...grid([
  ja('あ', ['い', 'う', 'え', 'お'], 'あいうえおぁぃぅぇぉ'), ja('か', ['き', 'く', 'け', 'こ'], 'かきくけこ'), ja('さ', ['し', 'す', 'せ', 'そ'], 'さしすせそ'),
  ja('た', ['ち', 'つ', 'て', 'と'], 'たちつてとっ'), ja('な', ['に', 'ぬ', 'ね', 'の'], 'なにぬねの'), ja('は', ['ひ', 'ふ', 'へ', 'ほ'], 'はひふへほ'),
  ja('ま', ['み', 'む', 'め', 'も'], 'まみむめも'), ja('や', ['「', 'ゆ', '」', 'よ'], 'やゆよゃゅょ'), ja('ら', ['り', 'る', 'れ', 'ろ'], 'らりるれろ'),
  { t: '小゛゜', a: 'modify' }, ja('わ', ['を', 'ん', 'ー', '〜'], 'わをんゎー'), { t: '、。?!', o: '、', f: ['。', '？', '！', '…'], c: '、。？！' },
])] };
const en_flick = { cols: 5, rows: 4, flick: true, keys: [...flickSides(false), ...grid([
  { t: '@/-', o: '@', f: ['/', '-', '_', '1'], c: '@/-_1' }, { t: 'abc', o: 'a', f: ['b', 'c', '', '2'], c: 'abcABC2' }, { t: 'def', o: 'd', f: ['e', 'f', '', '3'], c: 'defDEF3' },
  { t: 'ghi', o: 'g', f: ['h', 'i', '', '4'], c: 'ghiGHI4' }, { t: 'jkl', o: 'j', f: ['k', 'l', '', '5'], c: 'jklJKL5' }, { t: 'mno', o: 'm', f: ['n', 'o', '', '6'], c: 'mnoMNO6' },
  { t: 'pqrs', o: 'p', f: ['q', 'r', 's', '7'], c: 'pqrsPQRS7' }, { t: 'tuv', o: 't', f: ['u', 'v', '', '8'], c: 'tuvTUV8' }, { t: 'wxyz', o: 'w', f: ['x', 'y', 'z', '9'], c: 'wxyzWXYZ9' },
  { t: 'a/A', a: 'modify' }, { t: "'\"()", o: "'", f: ['"', '(', ')', '0'], c: "'\"()0" }, { t: '.,?!', o: '.', f: [',', '?', '!', ':'], c: '.,?!:' },
])] };
const num_flick = { cols: 5, rows: 4, flick: true, keys: [...flickSides(true), ...grid([
  { t: '1', f: ['mg', 'mL', 'g', 'μg'] }, { t: '2', f: ['回', '日', '週', '時'] }, { t: '3', f: ['%', '℃', '°', '‰'] },
  { t: '4', f: ['mmHg', 'cmH₂O', 'hPa', 'Torr'] }, { t: '5', f: ['mg/dL', 'mEq/L', 'g/dL', 'U/L'] }, { t: '6', f: ['cm', 'mm', 'kg', 'm'] },
  { t: '7', f: ['歳', 'か月', '年', '分'] }, { t: '8', f: ['←', '↑', '→', '↓'] }, { t: '9', f: ['(−)', '(+)', '(±)', '(2+)'] },
  { t: '.', f: [',', '-', '/', ':'] }, { t: '0', f: ['〜', '×', '÷', '±'] }, { t: '=', f: ['+', '-', '*', '/'] },
])] };

const row = (chars, y, x0 = 0, hints = '', w = 1) => [...chars].map((c, i) => ({ x: x0 + i * w, y, w, h: 1, t: c, ...(hints[i] ? { s: hints[i], f: ['', hints[i], '', ''] } : {}) }));
const bottom = (y, jp) => [
  { x: 0, y, w: 1.25, h: 1, a: 'sym', t: '?123', k: 'sp' }, { x: 1.25, y, w: 1.25, h: 1, a: 'mode', t: 'あA', k: 'sp' },
  { x: 2.5, y, w: 1, h: 1, t: jp ? '、' : ',', f: ['', jp ? '！' : '!', '', ''], s: '!' },
  { x: 3.5, y, w: 3.5, h: 1, a: 'space', t: '空白' },
  { x: 7, y, w: 1, h: 1, t: jp ? '。' : '.', f: ['', jp ? '？' : '?', '', ''], s: '?' },
  { x: 8, y, w: 2, h: 1, a: 'enter', t: '改行', k: 'ac' },
];
const digits = y => row('1234567890', y);
const qwerty = (jp, num) => {
  const y = num ? 1 : 0;
  return { cols: 10, rows: 4 + y, flick: false, keys: [
    ...(num ? digits(0) : []),
    ...row('qwertyuiop', y, 0, num ? '' : '1234567890'),
    ...(jp ? row('asdfghjklー', y + 1, 0, '@#&*()「」/~') : row('asdfghjkl', y + 1, 0.5, '@#&*()-+/')),
    { x: 0, y: y + 2, w: 1.5, h: 1, a: 'shift', t: '⇧', k: 'sp' }, ...row('zxcvbnm', y + 2, 1.5, jp ? '%・：；…→％' : "%'\":;=_"), { x: 8.5, y: y + 2, w: 1.5, h: 1, a: 'backspace', t: '⌫', k: 'sp' },
    ...bottom(y + 3, jp)] };
};
const sym = (r1, r2, r3, jp, other) => ({ cols: 10, rows: 4, flick: false, keys: [
  ...row(r1, 0), ...row(r2, 1), { x: 0, y: 2, w: 1.5, h: 1, a: other, t: other === 'sym2' ? '=\\<' : '?123', k: 'sp' },
  ...row(r3, 2, 1.5), { x: 8.5, y: 2, w: 1.5, h: 1, a: 'backspace', t: '⌫', k: 'sp' },
  ...bottom(3, jp).map(k => k.a === 'sym' ? { ...k, a: 'main', t: '戻る' } : k)] });

const layouts = {
  ja_flick, en_flick, num_flick,
  ja_qwerty: qwerty(true, false), ja_qwerty_num: qwerty(true, true), en_qwerty: qwerty(false, false), en_qwerty_num: qwerty(false, true),
  ja_sym: sym('1234567890', '-/：；（）￥＆＠”', '・「」『』…〜', true, 'sym2'), en_sym: sym('1234567890', '-/:;()$&@"', "#%*+='_", false, 'sym2'),
  ja_sym2: sym('［］｛｝＃％＾＊＋＝', '＿＼｜～＜＞↑↓→←', '①②③ⅠⅡⅢ※', true, 'sym'), en_sym2: sym('[]{}#%^*+=', '_\\|~<>€£¥•', '°±×÷≤≥µ', false, 'sym'),
};
for (const [n, l] of Object.entries(layouts)) for (const k of l.keys) {
  if (k.x + k.w > l.cols + 1e-6 || k.y + k.h > l.rows) throw new Error(`${n}: はみ出し ${JSON.stringify(k)}`);
  for (const o of l.keys) if (o !== k && k.x < o.x + o.w - 1e-6 && o.x < k.x + k.w - 1e-6 && k.y === o.y) throw new Error(`${n}: 重なり ${k.t} ${o.t}`);
}
fs.writeFileSync(path.join(ROOT, 'shared/data/layouts.json'), JSON.stringify(layouts));

const theme = (name, dark, c, extra = {}) => ({ name, dark, bg: c[0], bg2: c[1], key: c[2], keySpecial: c[3], accent: c[4], text: c[5], textSpecial: c[6], textAccent: c[7], hint: c[8],
  bgOpacity: 1, keyOpacity: 1, image: '', imageOpacity: 1, imageBlur: 0, radius: 8, gap: 3, border: 0, borderColor: c[3], shadow: !dark, fontScale: 1, bold: false, ...extra });
const themes = [
  theme('クリニック', false, ['#DCE6EA', '#DCE6EA', '#FFFFFF', '#BCCDD4', '#0F7C8A', '#12262B', '#1E3A41', '#FFFFFF', '#6B8188']),
  theme('夜勤', true, ['#15191C', '#15191C', '#2B3236', '#1F2528', '#3FA7B5', '#E9F0F2', '#C3D0D4', '#06181B', '#87979C']),
  theme('ホワイト', false, ['#F1F2F4', '#F1F2F4', '#FFFFFF', '#D5D8DD', '#2563C9', '#16181C', '#2C3036', '#FFFFFF', '#777E88']),
  theme('ブラック', true, ['#000000', '#000000', '#1C1C1E', '#101012', '#E8E8EA', '#FFFFFF', '#D0D0D4', '#000000', '#8C8C92'], { border: 1, borderColor: '#2C2C30' }),
  theme('さくら', false, ['#F8E3E8', '#F3D3DE', '#FFFBFC', '#EFC3D0', '#B83A62', '#47202D', '#5E2B3C', '#FFFFFF', '#9A6677'], { radius: 14 }),
  theme('若葉', false, ['#E2ECD9', '#D2E3C6', '#FCFEFA', '#BFD4AF', '#3F7A2E', '#1F2E19', '#2E4425', '#FFFFFF', '#6D8262']),
  theme('手術室', true, ['#0E3B3A', '#0A2A2E', '#185553', '#114544', '#F2C14E', '#E8F6F3', '#C4E3DE', '#2B2005', '#8CBAB4']),
  theme('夕焼け', true, ['#3A1C40', '#8A3B3F', '#5D3350', '#472642', '#FFB45E', '#FFF1E6', '#F2D5C8', '#3A1C10', '#D3A6A0'], { keyOpacity: 0.75, radius: 12 }),
  theme('すりガラス', false, ['#C9D6E4', '#E6DDEB', '#FFFFFF', '#FFFFFF', '#3A5DAE', '#1B2333', '#1B2333', '#FFFFFF', '#5F6B80'], { keyOpacity: 0.55, radius: 12, shadow: false }),
  theme('ハイコントラスト', true, ['#000000', '#000000', '#000000', '#000000', '#FFE600', '#FFFFFF', '#FFFFFF', '#000000', '#FFE600'], { border: 2, borderColor: '#FFFFFF', bold: true, fontScale: 1.1 }),
];
fs.writeFileSync(path.join(ROOT, 'shared/data/themes.json'), JSON.stringify(themes, null, 1));

const words = s => s.trim().split(/\s+/);
const symbols = [
  { name: '医療', items: words('mg mL μg g kg mg/dL g/dL mEq/L mmol/L U/L IU/L ng/mL pg/mL mL/min mL/h γ mmHg cmH₂O hPa bpm ℃ % SpO₂ PaO₂ PaCO₂ FiO₂ HCO₃⁻ Na⁺ K⁺ Cl⁻ Ca²⁺ Mg²⁺ HbA1c (+) (−) (±) (2+) (3+) ↑ ↓ → ↗ ↘ Ⅰ Ⅱ Ⅲ Ⅳ Ⅴ ♂ ♀ α β γ δ × ÷ ≧ ≦ ½ Rp) s/o r/o n.p. p.r.n. q.d. b.i.d. t.i.d.') },
  { name: '記号', items: words('、 。 ・ ： ； ？ ！ … ‥ 〜 ー ― ／ ＼ ｜ ＆ ＠ ＃ ＊ ※ 〒 々 〆 〇 ● ○ ◎ ■ □ ▲ △ ▼ ▽ ◆ ◇ ★ ☆ ♪ ♡ ♥ ✓ ✕ § ¶ † ‡ № ℡ © ® ™ ¥ $ € £') },
  { name: '括弧', items: words('「 」 『 』 （ ） 【 】 ［ ］ ｛ ｝ 〔 〕 〈 〉 《 》 “ ” ‘ ’ ( ) [ ] { } < >') },
  { name: '数学', items: words('＋ − ± × ÷ ＝ ≠ ≒ ≡ ＜ ＞ ≦ ≧ ≪ ≫ ∞ √ ∛ ∑ ∏ ∫ ∂ ∆ ∇ ∝ ∠ ⊥ ∥ ∴ ∵ ∈ ∋ ⊂ ⊃ ∪ ∩ ∧ ∨ ¬ ⇒ ⇔ ∀ ∃ ° ′ ″ ‰ ⁰ ¹ ² ³ ⁴ ⁵ ⁶ ⁷ ⁸ ⁹ ⁺ ⁻ ₀ ₁ ₂ ₃ ₄ ₅ ₆ ₇ ₈ ₉') },
  { name: '矢印', items: words('→ ← ↑ ↓ ↔ ↕ ↗ ↘ ↙ ↖ ⇒ ⇐ ⇑ ⇓ ⇔ ➡ ⬅ ⬆ ⬇ ↩ ↪ ⟳ ⟲') },
  { name: '番号', items: words('① ② ③ ④ ⑤ ⑥ ⑦ ⑧ ⑨ ⑩ ⑪ ⑫ ⑬ ⑭ ⑮ ⑯ ⑰ ⑱ ⑲ ⑳ Ⅰ Ⅱ Ⅲ Ⅳ Ⅴ Ⅵ Ⅶ Ⅷ Ⅸ Ⅹ ⅰ ⅱ ⅲ ⅳ ⅴ ⅵ ⅶ ⅷ ⅸ ⅹ ㊤ ㊥ ㊦ ㈱ ㈲') },
  { name: 'ギリシャ', items: words('α β γ δ ε ζ η θ ι κ λ μ ν ξ ο π ρ σ τ υ φ χ ψ ω Α Β Γ Δ Ε Ζ Η Θ Ι Κ Λ Μ Ν Ξ Ο Π Ρ Σ Τ Υ Φ Χ Ψ Ω') },
  { name: '顔文字', items: ['(^^)', '(^_^)', '(^-^)', '(^o^)', '\\(^o^)/', '(^_^;)', '(^^;', '(>_<)', '(T_T)', '(;_;)', '(._.)', 'm(_ _)m', '<(_ _)>', '(´・ω・`)', '(｀・ω・´)', '(´∀｀)', '( ´ ▽ ` )', '(≧▽≦)', '(・∀・)', '( ˘ω˘ )', '(-_-)zzz', '(°_°)', '(゜o゜)', '(@_@)', '(*´ω｀*)', '(╹◡╹)', '٩( ᐛ )و', '(๑•̀ㅂ•́)و✧', '¯\\_(ツ)_/¯', 'orz', '(ToT)/~~~', '(￣ー￣)', '(#^.^#)', '(^_-)-☆', 'ヽ(´ー｀)ノ', '(´-`).｡oO'] },
];
fs.writeFileSync(path.join(ROOT, 'shared/data/symbols.json'), JSON.stringify(symbols));

const defaults = {
  jaLayout: 'flick', enLayout: 'qwerty', numberRow: false, height: 1, heightLandscape: 1, oneHanded: 'off', flickSensitivity: 1,
  toggleInput: false, flickGuide: true, haptic: 1, sound: false, medicalLevel: 1, fuzzy: true, learn: true, predict: true, autoCap: true,
  doubleSpace: true, clipboard: true, candidateSize: 1, privateUntil: 0,
  aiModel: 'claude-opus-5-6',
  ai: [
    { name: 'かな→漢字まじり文', prompt: '入力はひらがな、または変換を誤った日本語です。文脈に合う自然な漢字かな交じり文に直してください。医学用語は標準的な表記にしてください。' },
    { name: '誤字を直す', prompt: '誤字・脱字・変換ミス・助詞の誤りだけを直してください。言い回しや文体は変えないでください。' },
    { name: 'カルテ調にする', prompt: '診療録に書く簡潔な文体（体言止め・常体）に整えてください。' },
    { name: '丁寧な文面にする', prompt: 'メールや紹介状で使える、丁寧で読みやすい文面に整えてください。' },
    { name: '患者さん向けに言い換える', prompt: '専門用語を避け、患者さんやご家族に伝わるやさしい言葉に言い換えてください。' },
    { name: '要約する', prompt: '要点を落とさず短く要約してください。' },
    { name: '英語にする', prompt: '自然な英語に翻訳してください。医学用語は医学論文で使われる標準的な英語にしてください。' },
    { name: '日本語にする', prompt: '自然な日本語に翻訳してください。医学用語は日本の学会で使われる標準的な訳語にしてください。' },
    { name: '用語を説明する', prompt: '入力された医学用語の読み、英語名、意味を3行以内で説明してください。' },
  ],
  snippets: [
    { title: 'SOAP', text: 'S：\nO：\nA：\nP：' },
    { title: 'バイタル', text: 'BT 　℃、BP 　/　 mmHg、HR 　/min、RR 　/min、SpO₂ 　%（室内気）' },
    { title: '身体所見（正常）', text: '意識清明。眼瞼結膜に貧血なし、眼球結膜に黄疸なし。頸部リンパ節腫脹なし。呼吸音清、左右差なし。心音整、心雑音なし。腹部は平坦・軟、圧痛なし、腸蠕動音正常。下腿浮腫なし。' },
    { title: '紹介状の書き出し', text: '平素より大変お世話になっております。\n下記の患者さんをご紹介申し上げます。ご高診のほど、何卒よろしくお願い申し上げます。' },
    { title: '紹介の御礼', text: 'このたびは患者さんをご紹介いただき、誠にありがとうございました。' },
    { title: 'お世話になっております', text: 'いつもお世話になっております。' },
  ],
  theme: themes[0],
};
fs.writeFileSync(path.join(ROOT, 'shared/data/defaults.json'), JSON.stringify(defaults, null, 1));
console.log(Object.keys(layouts).join(' '), themes.length, symbols.map(s => s.items.length).join(' '));
