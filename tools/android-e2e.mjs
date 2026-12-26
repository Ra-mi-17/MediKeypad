// 端末（エミュレーター）上で実際にキーを押して、入力結果を確かめる。
//   node tools/android-e2e.mjs [画像の保存先]      ※デバッグ版をインストール済みのこと。学習・設定は初期化される
import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import zlib from 'node:zlib';
const out = process.argv[2];
const layouts = JSON.parse(fs.readFileSync(new URL('../shared/data/layouts.json', import.meta.url)));
const env = { ...process.env, MSYS_NO_PATHCONV: '1' };
const adb = (...a) => execFileSync('adb', a, { env, encoding: 'utf8', maxBuffer: 1 << 26 });
const sh = c => adb('shell', c);
const sleep = ms => Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, ms);
const shot = n => { if (out) fs.writeFileSync(`${out}/${n}.png`, execFileSync('adb', ['exec-out', 'screencap', '-p'], { env, maxBuffer: 1 << 26 })); };
const PKG = 'com.medikeypad', IME = `${PKG}/.ime.KeyboardService`;

const debug = !/not debuggable|unknown package/.test(sh(`run-as ${PKG} id 2>&1 || true`));
let layout, W, bottom, density, scale = 1, gap = 0;   // gap: 「位置・高さ」で持ち上げた分
function measure() {
  const size = sh('dumpsys window displays').match(/cur=(\d+)x(\d+)/); W = +size[1];
  density = +sh('wm density').match(/(\d+)\s*$/)[1] / 160;
  const nav = sh('dumpsys window').match(/type=(?:navigationBars|ITYPE_NAVIGATION_BAR),? frame=\[(\d+),(\d+)\]\[(\d+),(\d+)\]/);
  bottom = nav && +nav[1] === 0 && +nav[2] > 0 ? +nav[2] : +size[2]; gap = 0;
  if (/mImeDrawsImeNavBar=true/.test(sh('dumpsys input_method'))) bottom = Math.min(bottom, +size[2] - Math.round(48 * density));   // ジェスチャー操作では、キーボード切り替えボタンの段がキーの下に付く
  if (+sh('getprop ro.build.version.sdk') < 35) bottom = +size[2] - Math.round(48 * density);   // 古いOSのキーボードの下には、標準の高さのバーが付く
}
const use = n => { layout = layouts[n]; };
function pos(k) {
  const row = 54 * density * scale, h = row * 4 + (layout.rows > 4 ? row * 0.8 : 0), top = bottom - (4 + gap) * density - h, cw = W / layout.cols, rh = h / layout.rows;
  return [(k.x + k.w / 2) * cw, top + (k.y + k.h / 2) * rh].map(Math.round);
}
const barY = () => Math.round(bottom - (54 * 4 * scale + (layout.rows > 4 ? 54 * 0.8 * scale : 0) + 4 + gap + 22) * density);
function cmd(c) {  // c: 文字、または {動作}
  if (c.startsWith('{')) { const k = layout.keys.find(k => k.a === c.slice(1, -1)); const [x, y] = pos(k); return `input tap ${x} ${y}`; }
  for (const k of layout.keys) {
    if (!k.a && (k.o ?? k.t) === c) { const [x, y] = pos(k); return `input tap ${x} ${y}`; }
  }
  for (const k of layout.keys) {
    const d = k.f?.indexOf(c) ?? -1; if (d < 0 || k.a) continue;
    const [x, y] = pos(k), r = Math.round(45 * density); return `input swipe ${x} ${y} ${x + [-r, 0, r, 0][d]} ${y + [0, -r, 0, r][d]} 60`;
  }
  const small = { が: 'か', ぎ: 'き', ぐ: 'く', げ: 'け', ご: 'こ', じ: 'し', ず: 'す', ぜ: 'せ', だ: 'た', ど: 'と', で: 'て', ば: 'は', び: 'ひ', ぶ: 'ふ', ょ: 'よ', ゅ: 'ゆ', ゃ: 'や' }[c];
  if (small) return cmd(small) + '; ' + cmd('{modify}');
  if (c === 'っ') return [cmd('つ'), cmd('{modify}')].join('; ');
  throw Error('キーがありません: ' + c);
}
const type = s => { sh((s.match(/\{[^}]+\}|./gu) ?? []).map(cmd).join('; ')); sleep(350); };
const bar = x => { sh(`input tap ${Math.round(x * density)} ${barY()}`); sleep(400); };
let at = '';   // 'page': ブラウザのアドレス欄を除いた、ページの中の入力欄
const fields = () => { sh('uiautomator dump /sdcard/u.xml'); return (sh('cat /sdcard/u.xml').match(/<node[^>]*class="android.widget.EditText"[^>]*>/g) ?? []).filter(n => at !== 'page' || !/resource-id="[^"]*:id\/url_/.test(n)); };
/** キーボードが出て、せり上がる動きが止まるまで待つ（途中で押すと、別の場所に当たる） */
function settle() {
  let last;
  for (let i = 0; i < 20; i++) {
    const b = execFileSync('adb', ['exec-out', 'screencap'], { env, maxBuffer: 1 << 26 }), now = zlib.crc32(b.subarray(b.length - Math.round(200 * density) * W * 4));
    if (now === last && /mInputShown=true/.test(sh('dumpsys input_method'))) return; last = now; sleep(150);
  }
  throw Error('キーボードの表示が落ち着きません');
}
function tapField() {
  for (let i = 0; i < 5; i++) {
    const b = fields()[0]?.match(/bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"/);
    if (b) { sh(`input tap ${(+b[1] + +b[3]) >> 1} ${(+b[2] + +b[4]) >> 1}`); sleep(900); measure(); settle(); return; } sleep(1000);
  }
  throw Error('入力欄が見つかりません');
}
function field() {
  for (let i = 0; i < 4; i++) { try { const m = fields(); if (m.length) return m[0].match(/ text="([^"]*)"/)[1].replace(/&#(\d+);/g, (_, n) => String.fromCodePoint(+n)).replaceAll('&amp;', '&'); } catch { /* 再試行 */ } sleep(400); }
  throw Error('入力欄が見つかりません');
}
function start(settings = {}) {
  if (!debug) sh(`pm clear ${PKG}; ime enable ${IME}`);  // 配布版は中のファイルに触れないので丸ごと初期化する
  else sh(`am force-stop ${PKG}; run-as ${PKG} sh -c 'mkdir -p files; rm -rf files/learning files/settings.json shared_prefs/recent.xml; echo ${Buffer.from(JSON.stringify(settings)).toString('base64')} | base64 -d > files/settings.json'`);
  sh(`ime set ${IME}; am start -W -n ${PKG}/.settings.MainActivity`); sleep(1500);
  at = ''; tapField();
}
let bad = 0;
const check = (name, want, got = field()) => { const ok = want instanceof RegExp ? want.test(got) : got === want; if (!ok) bad++; console.log(`${ok ? 'OK  ' : 'NG  '}${name}: ${JSON.stringify(got)}${ok ? '' : ' 期待: ' + want}`); };

sh(`ime enable ${IME}; settings put secure show_ime_with_hard_keyboard 1; logcat -c`);
const only = process.argv[3];
const tests = {
  flick() {
    start(); use('ja_flick');
    type('しんきんこうそく'); check('フリックの未確定', 'しんきんこうそく'); shot('flick_candidates');
    type('{space}'); shot('flick_convert'); type('{enter}'); check('変換して確定', '心筋梗塞');
    type('{undo}'); check('確定の取り消し', 'しんきんこうそく'); bar(50); check('候補をタップ', '心筋梗塞');
    type('の'); type('{enter}'); type('{backspace}'); check('削除', '心筋梗塞');
    type('じゅうしょう'); type('{space}{enter}'); check('濁点・小文字', /^心筋梗塞(重症|重傷)$/);
    type('{mode}'); use('en_qwerty'); type('dyspnea'); check('英語', /重[症傷]dyspnea$/); type('{space}'); check('英語の空白', /dyspnea $/);
  },
  romaji() {
    if (!debug) { console.log('--  ローマ字はデバッグ版でだけ試験します'); return; }
    start({ jaLayout: 'qwerty' }); use('ja_qwerty');
    type('koukeTuatu'.toLowerCase()); check('ローマ字の未確定', 'こうけつあつ'); type('{space}'); shot('qwerty_convert'); type('{enter}'); check('ローマ字変換', '高血圧');
    type('copd'); shot('abbreviation'); type('{space}{enter}'); check('略語', /^高血圧(COPD|慢性閉塞性肺疾患)$/);
  },
  english() {
    start(); use('ja_flick'); type('{mode}'); use('en_qwerty');
    shot('english'); type('fever'); type('{space}'); type('{space}'); check('自動大文字とピリオド', 'Fever. ');
  },
  symbols() {   // 記号と数字も入力中になり、候補が出るか（候補の2番目を押して確かめる）
    start({}); use('ja_flick'); type('{mode}'); use('en_qwerty'); type('hb{shift}a1c'); shot('en_hba1c'); check('英語: 数字をはさむ語', 'HbA1c'); type('{space}');
    type('('); shot('en_paren'); bar(75); check('英語: 記号の候補', 'HbA1c ()'); type('{space}');
    type('ok'); type(','); shot('en_comma'); type('12'); shot('en_digits'); check('英語: 語・記号・数字', 'HbA1c () ok,12'); type('{enter}'); check('英語: 実行キー1回で改行', 'HbA1c () ok,12\n'); type('dyspn'); shot('en_after'); type('{space}');
    start({}); use('ja_flick'); type('、'); shot('ja_comma'); type('しんきんこうそく{space}{enter}'); check('日本語: 記号の後も変換できる', '、心筋梗塞');
    type('「'); shot('ja_bracket'); type('」'); type('{left}'); type('あ{enter}'); check('日本語: かっこの中へ戻る', '、心筋梗塞「あ」');
    start({}); use('ja_flick'); type('あか'); { const [x, y] = pos(layout.keys.find(k => k.a === 'space')); sh(`input swipe ${x} ${y} ${x - 40 * density} ${y} 400`); sleep(400); } type('さ{enter}'); shot('drag'); check('入力中に空白キーでカーソルを動かしても消えない', /^(?=.*さ)(?=.*あ)(?=.*か).{3}$/);
    start({}); use('ja_flick'); type('{num}'); use('num_flick'); type('120'); const mm = layout.keys.find(k => k.f?.includes('mmHg')), [x, y] = pos(mm); sh(`input swipe ${x} ${y} ${x - Math.round(45 * density)} ${y} 60`); sleep(300); shot('num_unit'); check('数字と単位', '120mmHg');
  },
  units() {   // 数字の前の項目名に合う単位が、2番目の候補に出るか
    start({}); use('ja_flick'); type('たいじゅう{space}{enter}'); type('{num}'); use('num_flick'); type('60'); shot('unit_kg'); type('{space}{space}{enter}'); check('体重の後は kg', '体重60kg');
    type('{enter}{main}'); use('ja_flick'); type('けつあつ{space}{enter}'); type('{num}'); use('num_flick'); type('120'); type('/'); type('80'); shot('unit_bp'); type('{enter}'); shot('unit_next'); bar(136); check('血圧を確定した後の予測', '体重60kg\n血圧120/80mmHg');
    start({}); use('ja_flick'); type('{num}'); use('num_flick'); type('12'); type('/'); type('25'); shot('unit_date'); type('{enter}'); check('日付らしい数', '12/25');
    start({}); use('ja_flick'); type('{mode}'); use('en_qwerty'); type('hr{space}'); type('72'); shot('unit_hr'); bar(90); check('英語: 空白をはさんだ項目名', 'Hr 72/min');
  },
  order() {   // 確定と次の操作が続く場面で、文字の順番が保たれるか
    start({}); use('ja_flick'); type('しんきん{space}'); const w = field(); type('、'); check('変換中に句読点', w + '、');
    type('しんきん{space}'); type('あ'); check('変換中に次の文字', w + '、' + w + 'あ'); type('{enter}');
    type('あ{enter}{undo}'); check('取り消して入れ直す', w + '、' + w + 'ああ');
  },
  extra() {
    if (!debug) return;
    start({ toggleInput: true }); use('ja_flick'); type('かかか'); check('連打入力', 'く'); type('{enter}');
    type('{num}'); use('num_flick'); type('120'); type('/'); type('80'); check('数字の未確定', 'く120/80'); shot('numbers'); type('{enter}'); type('{main}'); use('ja_flick');
    type('{mode}'); use('en_qwerty'); type('{shift}{shift}'); type('ECG'.toLowerCase()); check('大文字固定', /ECG$/); type('{space}'); type('{mode}'); use('ja_flick');
    const [x, y] = pos(layout.keys.find(k => k.a === 'backspace')); sh(`input swipe ${x} ${y} ${x - 60 * density} ${y} 80`); sleep(400); check('左フリックで行頭まで削除', '');
    type('たいちようえん'); type('{space}{space}{enter}'); check('濁点の省略を補う', '大腸炎');
  },
  browser() {   // アドレス欄（検索欄を兼ねる）と、変換しない欄。Chrome がなければ、エミュレーターの試験用ブラウザを使う
    const chrome = /com\.android\.chrome$/m.test(sh('pm list packages')), app = chrome ? 'com.android.chrome/com.google.android.apps.chrome.Main' : 'org.chromium.webview_shell/.WebViewBrowserActivity';
    start(); use('ja_flick'); console.log('--  ' + app);
    // 初回の案内を出さない（試験用のエミュレーターだけ）
    if (chrome) sh("am set-debug-app --persistent com.android.chrome; echo 'chrome --disable-fre --no-default-browser-check --no-first-run' > /data/local/tmp/chrome-command-line; pm grant com.android.chrome android.permission.POST_NOTIFICATIONS");
    const open = html => { sh(`am force-stop ${app.split('/')[0]}; am start -W -n ${app} -a android.intent.action.VIEW -d '${html}'`); sleep(3000); };
    open('about:blank'); at = ''; tapField(); shot('url_start');
    type('しんきんこうそく'); shot('url_candidates'); check('アドレス欄の未確定', /しんきんこうそく/); type('{space}{enter}'); check('アドレス欄で変換', /^心筋梗塞/); shot('url_done');
    type('{mode}'); use('en_qwerty'); type('a.b'); check('アドレス欄の英字', /^心筋梗塞a\.b/); type('exampl'); shot('url_english'); check('アドレス欄の英語の予測中も打ったまま', /^心筋梗塞a\.bexampl/); type('{mode}'); use('ja_flick');
    open('data:text/html,<meta%20name=viewport%20content=width=device-width><input%20type=email%20style=font-size:40px;margin-top:20px;width:90%>'); at = 'page'; tapField(); shot('email');
    use('en_qwerty'); type('a.b'); check('メールアドレス欄は英字の直接入力', 'a.b');
    open('data:text/html,<meta%20name=viewport%20content=width=device-width><input%20type=search%20style=font-size:40px;margin-top:20px;width:90%>'); tapField(); shot('page_search');
    use('ja_flick'); type('しんきんこうそく{space}{enter}'); check('ページの中の検索欄（日本語に戻る）', '心筋梗塞');
    type('たいじゅう{space}{enter}'); type('{num}'); use('num_flick'); type('60'); shot('page_unit'); type('{space}{space}{enter}'); check('ページの中でも単位を選ぶ', '心筋梗塞体重60kg');
    // 未確定のまま送信すると欄が空になるページ（配布版でも確かめられるように、ブラウザでも試す）
    open('data:text/html,' + encodeURIComponent('<meta name=viewport content=width=device-width><input id=f style=font-size:40px;margin-top:20px;width:90%><p><button style=font-size:40px;width:90%;height:90px onclick="f.value=String();f.focus()">OK</button>').replaceAll("'", '%27')); tapField(); use('ja_flick');
    type('かさ'); check('ページの中の未確定', 'かさ'); { const b = fields()[0].match(/bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"/); sh(`input tap ${W >> 1} ${+b[4] + Math.round(85 * density)}`); sleep(900); } check('ページのボタンで空になる', ''); shot('page_send'); type('た'); check('空になった後の入力', 'た'); type('{enter}');
    at = ''; sh(`am force-stop ${app.split('/')[0]}`);
  },
  panels() {
    start(); use('ja_flick');
    bar(38); shot('emoji'); sh(`input tap ${W / 2 | 0} ${bottom - Math.round(130 * density)}`); sleep(300); check('絵文字', /\p{Extended_Pictographic}/u);
    sh(`input tap ${Math.round(W * 0.1)} ${bottom - Math.round(24 * density)}`); sleep(300); bar(108); shot('symbols');
    sh(`input tap ${Math.round(W * 0.1)} ${bottom - Math.round(24 * density)}`); sleep(300); bar(175); shot('snippets');
  },
  expand() {   // 背景画像があっても、広げた候補や絵文字の下地が候補欄と同じ色になるか（1色の画像を背景にして、画素の色を比べる）
    if (!debug) return;
    const chunk = (t, b) => { const x = Buffer.concat([Buffer.from(t), b]), n = Buffer.alloc(4), c = Buffer.alloc(4); n.writeUInt32BE(b.length); c.writeUInt32BE(zlib.crc32(x)); return Buffer.concat([n, x, c]); };
    const head = Buffer.from([0, 0, 0, 8, 0, 0, 0, 8, 8, 2, 0, 0, 0]), rows = Buffer.concat(Array(8).fill(Buffer.from([0, ...Array(8).fill([255, 0, 200]).flat()])));
    const png = Buffer.concat([Buffer.from('89504e470d0a1a0a', 'hex'), chunk('IHDR', head), chunk('IDAT', zlib.deflateSync(rows)), chunk('IEND', Buffer.alloc(0))]).toString('base64');
    sh(`run-as ${PKG} sh -c 'mkdir -p files/images; echo ${png} | base64 -d > files/images/t.png'`);
    const pixels = (...ys) => { const b = execFileSync('adb', ['exec-out', 'screencap'], { env, maxBuffer: 1 << 26 }), w = b.readUInt32LE(0), h = b.readUInt32LE(4), at = b.length - w * h * 4; return ys.map(y => [...b.subarray(at + (y * w + w - 2) * 4).subarray(0, 3)].join()); };
    for (const theme of [{ image: 't.png' }, { image: 't.png', bg: '#101418', bg2: '#101418', text: '#FFFFFF' }]) {
      start({ theme }); use('ja_flick'); type('しん');
      const y = barY(), low = bottom - Math.round(30 * density), more = () => { sh(`input tap ${W - Math.round(66 * density)} ${y}`); sleep(600); };
      const [strip, keys] = pixels(y, low); check('キー面は画像のまま', '255,0,200', keys); check('候補欄には下地がある', 'true', String(strip !== keys));
      more(); shot('expanded_' + (theme.bg ? 'dark' : 'light')); check('広げた候補の下地', [strip, strip, strip].join(' '), pixels(y, y + Math.round(40 * density), low).join(' '));
      more(); check('閉じると元に戻る', [strip, keys].join(' '), pixels(y, low).join(' ')); type('{enter}');
      bar(48); bar(38); check('絵文字の下地', strip, pixels(bottom - Math.round(130 * density))[0]); shot('expanded_emoji');
    }
  },
  place() {
    const open = () => /mInputShown=true/.test(sh('dumpsys input_method'));
    start(); use('ja_flick'); check('キーボードが開く', 'true', String(open()));
    sh(`input tap ${W - Math.round(22 * density)} ${barY()}`); sleep(900); check('閉じるボタン', 'false', String(open()));
    start(); type('あ'); sh(`input tap ${W - Math.round(22 * density)} ${barY()}`); sleep(900); check('入力中でも閉じる', 'false', String(open()));
    start(); sh(`input swipe ${Math.round(330 * density)} ${barY()} ${Math.round(10 * density)} ${barY()} 150`); sleep(900); bar(150); shot('adjust_start');
    for (let i = 0; i < 5; i++) { bar(90); gap += 8; } shot('adjust_up'); bar(150); gap -= 8; bar(30); shot('raised');
    type('しんきんこうそく{space}{enter}'); check('持ち上げた位置で入力', '心筋梗塞'); shot('predictions');
    bar(48); shot('menu'); bar(38); sh(`input tap ${W / 2 | 0} ${bottom - Math.round((130 + gap) * density)}`); sleep(300); check('予測からメニューへ', /^心筋梗塞\p{Extended_Pictographic}/u);
  },
  rotate() {   // 画面を回した後に開いたとき、1文字打つ前と後で、キーボードの位置が変わらないか
    const turn = n => { sh(`settings put system accelerometer_rotation 0; settings put system user_rotation ${n}`); sleep(1800); };
    const frame = () => sh('dumpsys window InputMethod').match(/ frame=(\[-?\d+,(-?\d+)\]\[-?\d+,-?\d+\])/), hide = () => { sh('input keyevent 111'); sleep(600); };
    const same = name => {
      tapField(); shot('rotate_' + name); const a = frame(); sh(`input tap ${W >> 1} ${+a[2] + Math.round(64 * density)}`); sleep(700);
      check(name + ': 打っても位置が変わらない', a[1], frame()[1]); check(name + ': 1文字入る', /^[ぁ-ん]+$/); sh('input keyevent 67'); hide();
    };
    try {
      start(); hide(); turn(1); turn(0); same('横から縦に戻して開く'); turn(1); same('横で開く'); turn(3); same('逆向きの横で開く'); turn(0); same('もう一度縦で開く');
    } finally { turn(0); }
  },
};
// 未確定のまま送信して入力欄が空になったとき、前の文字が次の入力に混ざらないか（空にする方法ごとに。restart は文字が変わるたびに入力欄をつなぎ直すアプリ）
for (const mode of ['set', 'clear', 'compose', 'web', 'restart']) tests['send_' + mode] = () => {
  if (!debug) return;
  const ui = () => { for (let i = 0; i < 4; i++) { if (/dumped to/.test(sh('rm -f /sdcard/u.xml; uiautomator dump /sdcard/u.xml 2>&1'))) break; sleep(400); } return sh('cat /sdcard/u.xml'); };
  const center = b => [(+b[1] + +b[3]) >> 1, (+b[2] + +b[4]) >> 1], sent = () => ui().match(/text="(済:[^"]*)"/)?.[1] ?? '';
  start(); sh(`am start -W -n ${PKG}/.ChatActivity --es mode ${mode}`); sleep(1500); tapField(); use('ja_flick');
  const [bx, by] = center(ui().match(/<node[^>]*text="送信"[^>]*bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"/));
  const send = () => { sh(`input tap ${bx} ${by}`); sleep(700); };
  type('かさ'); check('送信前', 'かさ'); send(); shot('send_' + mode); check('未確定の文も送信される', '済:かさ', sent());
  type('た'); check('未確定で送信した後', 'た'); type('な'); check('続けて入力', 'たな');
  type('{space}'); const w = field(); send(); check('変換中に送信', '済:' + w, sent()); type('は'); check('変換中に送信した後', 'は'); type('{enter}'); check('確定', 'は');
};
for (const [n, f] of Object.entries(tests)) if (!only || only.split(',').includes(n)) { try { f(); } catch (e) { bad++; console.log('NG  ' + n + ': ' + e.message); shot('error_' + n); } }
const crash = sh('logcat -d -b crash').trim(); if (crash.includes(PKG)) { bad++; console.log(crash.slice(0, 3000)); }
console.log(bad ? `${bad}件失敗` : 'すべて成功'); process.exit(bad ? 1 : 0);
