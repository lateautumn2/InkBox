/* =====================================================================
   墨匣 InkBox ·「泼墨」主题 —— 共享渲染库
   被 boards.html（静态设计图）与 prototype.html（交互原型）共同使用。
   ===================================================================== */
(function (global) {
  const A = 'assets/';

  /* ---------------- 图标（24 栅格 · 1.6 线宽 · 圆头） ---------------- */
  const P = {
    back: '<path d="M15 5l-7 7 7 7"/>',
    search: '<circle cx="11" cy="11" r="6.5"/><path d="M20 20l-4.2-4.2"/>',
    plus: '<path d="M12 5v14M5 12h14"/>',
    bookmark: '<path d="M7 3.5h10v17l-5-4-5 4z"/>',
    headphones: '<path d="M4 15v-3a8 8 0 0116 0v3"/><rect x="3.5" y="14" width="4" height="6.5" rx="1.6"/><rect x="16.5" y="14" width="4" height="6.5" rx="1.6"/>',
    more: '<circle cx="5" cy="12" r="1.3" fill="currentColor" stroke="none"/><circle cx="12" cy="12" r="1.3" fill="currentColor" stroke="none"/><circle cx="19" cy="12" r="1.3" fill="currentColor" stroke="none"/>',
    toc: '<path d="M9 6.5h11M9 12h11M9 17.5h7"/><path d="M4.5 6.5h.01M4.5 12h.01M4.5 17.5h.01" stroke-width="2.6"/>',
    type: '<path d="M3.5 18.5L8.5 6l5 12.5M5.5 14h6"/><path d="M14.5 18.5l3.3-8 3.3 8M15.6 16h4.4"/>',
    moon: '<path d="M19.5 14.6A7.6 7.6 0 019.4 4.5a7.8 7.8 0 1010.1 10.1z"/>',
    sun: '<circle cx="12" cy="12" r="4"/><path d="M12 2.5v2M12 19.5v2M2.5 12h2M19.5 12h2M5.3 5.3l1.4 1.4M17.3 17.3l1.4 1.4M5.3 18.7l1.4-1.4M17.3 6.7l1.4-1.4"/>',
    turn: '<path d="M5 3.5h9.5l4.5 4.5v12.5H5z"/><path d="M14.5 3.5V8H19"/><path d="M8.5 13h7M8.5 16.5h4.5"/>',
    book: '<path d="M2.8 5.6C5 4.4 8.3 4.5 12 6.3c3.7-1.8 7-1.9 9.2-.7v13.2c-2.2-1.2-5.5-1.1-9.2.7-3.7-1.8-7-1.9-9.2-.7z"/><path d="M12 6.3v13.2"/>',
    ebook: '<rect x="5.5" y="2.8" width="13" height="18.4" rx="2.2"/><path d="M9 7.5h6M9 11h6M9 14.5h4"/>',
    shelf: '<path d="M4.5 4v16M9 4v16M4.5 8h4.5M13.2 5.2l3.9-1 3.9 15.6-3.9 1z"/><path d="M3 20.2h18"/>',
    manga: '<rect x="3.5" y="3.5" width="17" height="17" rx="1.5"/><path d="M3.5 12.5h9.5M13 3.5v17M13 9h7.5"/>',
    import: '<path d="M12 3.5v11M7.5 10l4.5 4.5 4.5-4.5"/><path d="M4 16v4.5h16V16"/>',
    me: '<circle cx="12" cy="8.5" r="4"/><path d="M4.5 20.5c1.3-3.9 4.1-5.8 7.5-5.8s6.2 1.9 7.5 5.8"/>',
    chevL: '<path d="M14.5 6l-6 6 6 6"/>',
    chevR: '<path d="M9.5 6l6 6-6 6"/>',
    chevD: '<path d="M6 9.5l6 6 6-6"/>',
    play: '<path d="M8 5.2v13.6L19 12z" fill="currentColor"/>',
    pause: '<path d="M8.5 5v14M15.5 5v14" stroke-width="2.6"/>',
    prev: '<path d="M18 6v12L9 12z" fill="currentColor"/><path d="M6 6v12"/>',
    next: '<path d="M6 6v12l9-6z" fill="currentColor"/><path d="M18 6v12"/>',
    close: '<path d="M6.5 6.5l11 11M17.5 6.5l-11 11"/>',
    pen: '<path d="M4 20l1-4.5L16 4.5l3.5 3.5L8.5 19z"/><path d="M13.5 7l3.5 3.5"/>',
    copy: '<rect x="8.5" y="8.5" width="11.5" height="11.5" rx="2"/><path d="M15.5 8.5V5a1 1 0 00-1-1H5a1 1 0 00-1 1v9.5a1 1 0 001 1h3.5"/>',
    dict: '<path d="M5 4.5h10.5a2 2 0 012 2v13H7a2 2 0 01-2-2z"/><path d="M5 17.5a2 2 0 012-2h10.5M9 8.5h5"/>',
    underline: '<path d="M7 4v7a5 5 0 0010 0V4"/><path d="M5 20.5c2-1.2 4-1.2 7 0s5 1.2 7 0"/>',
    share: '<path d="M12 15V3.8M7.8 8l4.2-4.2L16.2 8"/><path d="M5 13v7.5h14V13"/>',
    timer: '<circle cx="12" cy="13.5" r="7"/><path d="M12 10v3.5l2.5 2M9.5 3h5"/>',
    wave: '<path d="M4 12h1M7.5 8.5v7M11 5v14M14.5 8v8M18 10v4M20.5 12h-.5"/>',
    sliders: '<path d="M4 7h9M17 7h3M4 17h3M11 17h9"/><circle cx="15" cy="7" r="2"/><circle cx="9" cy="17" r="2"/>',
    check: '<path d="M5 12.5l4.5 4.5L19 7"/>',
    minus: '<path d="M5 12h14"/>',
    pinch: '<path d="M7 7l4 4M17 17l-4-4M7 7v4M7 7h4M17 17v-4M17 17h-4"/>',
    globe: '<circle cx="12" cy="12" r="8.5"/><path d="M3.5 12h17M12 3.5c2.6 2.4 3.9 5.2 3.9 8.5s-1.3 6.1-3.9 8.5c-2.6-2.4-3.9-5.2-3.9-8.5S9.4 5.9 12 3.5z"/>',
    compass: '<circle cx="12" cy="12" r="8.5"/><path d="M15.8 8.2l-1.9 5.7-5.7 1.9 1.9-5.7z"/>',
    gear: '<g transform="translate(12 12) scale(.88) translate(-12 -12)"><circle cx="12" cy="12" r="3"/><path d="M19.4 15a1.65 1.65 0 0 0 .33 1.82l.06.06a2 2 0 0 1 0 2.83 2 2 0 0 1-2.83 0l-.06-.06a1.65 1.65 0 0 0-1.82-.33 1.65 1.65 0 0 0-1 1.51V21a2 2 0 0 1-2 2 2 2 0 0 1-2-2v-.09A1.65 1.65 0 0 0 9 19.4a1.65 1.65 0 0 0-1.82.33l-.06.06a2 2 0 0 1-2.83 0 2 2 0 0 1 0-2.83l.06-.06a1.65 1.65 0 0 0 .33-1.82 1.65 1.65 0 0 0-1.51-1H3a2 2 0 0 1-2-2 2 2 0 0 1 2-2h.09A1.65 1.65 0 0 0 4.6 9a1.65 1.65 0 0 0-.33-1.82l-.06-.06a2 2 0 0 1 0-2.83 2 2 0 0 1 2.83 0l.06.06a1.65 1.65 0 0 0 1.82.33H9a1.65 1.65 0 0 0 1-1.51V3a2 2 0 0 1 2-2 2 2 0 0 1 2 2v.09a1.65 1.65 0 0 0 1 1.51 1.65 1.65 0 0 0 1.82-.33l.06-.06a2 2 0 0 1 2.83 0 2 2 0 0 1 0 2.83l-.06.06a1.65 1.65 0 0 0-.33 1.82V9a1.65 1.65 0 0 0 1.51 1H21a2 2 0 0 1 2 2 2 2 0 0 1-2 2h-.09a1.65 1.65 0 0 0-1.51 1z"/></g>',
    swap: '<path d="M5 8h12M13.5 4.5L17 8l-3.5 3.5M19 16H7M10.5 12.5L7 16l3.5 3.5"/>',
    link: '<path d="M10 14a4 4 0 005.7 0l3-3a4 4 0 00-5.7-5.7l-1 1"/><path d="M14 10a4 4 0 00-5.7 0l-3 3a4 4 0 005.7 5.7l1-1"/>',
    qr: '<rect x="4" y="4" width="6" height="6" rx="1"/><rect x="14" y="4" width="6" height="6" rx="1"/><rect x="4" y="14" width="6" height="6" rx="1"/><path d="M14 14h2.5v2.5M20 14h.01M14 20h.01M17.5 20H20v-3.5"/>',
    clip: '<rect x="6" y="5" width="12" height="16" rx="2"/><path d="M9.5 5V3.8h5V5M9 11h6M9 15h4"/>',
    lock: '<rect x="5.5" y="10.5" width="13" height="9.5" rx="2"/><path d="M8.5 10.5V8a3.5 3.5 0 017 0v2.5"/>',
    cloud: '<path d="M7 18.5h9.5a4 4 0 00.8-7.9 5.5 5.5 0 00-10.6 1.3A3.4 3.4 0 007 18.5z"/>',
    bolt: '<path d="M13 3L5.5 13.5H12L11 21l7.5-10.5H12z"/>',
    funnel: '<path d="M4 6h16l-6 7.5V19l-4-2v-3.5z"/>',
  };
  const icon = (n, cls = '') => `<svg class="ic ${cls}" viewBox="0 0 24 24">${P[n] || ''}</svg>`;

  const statusBar = (opts = {}) => {
    if (opts.immersive) return `<div class="statusbar"><span></span><span class="cam"></span><span></span></div>`;
    return `<div class="statusbar ${opts.dim ? 'dim' : ''}"><span>9:41</span><span class="cam"></span><span class="sb-r">
      <svg width="16" height="11" viewBox="0 0 16 11" fill="currentColor"><rect x="0" y="7" width="3" height="4" rx=".7"/><rect x="4.3" y="5" width="3" height="6" rx=".7"/><rect x="8.6" y="2.5" width="3" height="8.5" rx=".7"/><rect x="12.9" y="0" width="3" height="11" rx=".7"/></svg>
      <svg width="15" height="11" viewBox="0 0 15 11" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round"><path d="M1 3.8a9.5 9.5 0 0113 0M3.3 6.3a6 6 0 018.4 0"/><circle cx="7.5" cy="9" r=".9" fill="currentColor"/></svg>
      <svg width="24" height="12" viewBox="0 0 24 12" fill="none"><rect x=".7" y=".7" width="19.6" height="10.6" rx="3" stroke="currentColor" stroke-opacity=".45" stroke-width="1.2"/><rect x="2.4" y="2.4" width="13" height="7.2" rx="1.6" fill="currentColor"/><path d="M22 4.2v3.6" stroke="currentColor" stroke-opacity=".45" stroke-width="1.4" stroke-linecap="round"/></svg>
    </span></div>`;
  };

  /* ---------------- 印章 ---------------- */
  const seal = (txt, size = 22, kind = 'yin') =>
    `<span class="seal ${kind}" style="width:${size}px;height:${size}px;font-size:${Math.round(size * 0.58)}px">${txt}</span>`;
  // 四字方印：右列先读（墨匣 / 藏书）
  const seal4 = (chars, size = 46, kind = 'yin') => {
    const c = chars.split('');
    const fs = Math.round(size * 0.36);
    return `<span class="seal ${kind}" style="width:${size}px;height:${size}px;display:inline-grid;grid-template-columns:1fr 1fr;grid-template-rows:1fr 1fr;grid-auto-flow:column;direction:rtl;padding:${size * 0.08}px;font-size:${fs}px;line-height:1">
      ${c.map((ch) => `<span style="display:flex;align-items:center;justify-content:center">${ch}</span>`).join('')}</span>`;
  };

  /* ---------------- 封面 ---------------- */
  const TONES = {
    ink: { bg: '#1b1b1b', line: 'rgba(255,255,255,.26)', slip: '#f4f2ec' },
    char: { bg: '#3b3b39', line: 'rgba(255,255,255,.24)', slip: '#f4f2ec' },
    grey: { bg: '#8e8d89', line: 'rgba(255,255,255,.34)', slip: '#fbfaf7' },
    white: { bg: '#efeee9', line: 'rgba(0,0,0,.18)', slip: '#ffffff' },
    zhu: { bg: '#5e2621', line: 'rgba(255,255,255,.22)', slip: '#f4ece6' },
    splash: { bg: '#f6f5f1', line: 'rgba(0,0,0,.16)', slip: '#ffffff', splash: true },
  };
  const cover = (b, w = 96) => {
    const t = TONES[b.tone] || TONES.ink;
    const n = [...String(b.t)].length;
    const inner = w * 4.25 / 3 * 0.62 - 8;
    const fs = Math.max(6, Math.min(Math.round(w * 0.12), Math.floor(inner / (n * 1.2))));
    return `<div class="cover" style="width:${w}px;--cv-bg:${t.bg};--cv-line:${t.line};--cv-slip:${t.slip}">
      ${t.splash ? `<img class="splash" src="${A}ink_splash_blob.png" alt="">` : ''}
      <div class="bind"><i style="top:12%"></i><i style="top:37%"></i><i style="top:63%"></i><i style="top:88%"></i></div>
      <div class="slip" style="font-size:${fs}px;height:62%;overflow:hidden">${b.t}</div>
    </div>`;
  };

  /* ---------------- 示例正文：《浮生六记·卷一 闺房记乐》（公版） ---------------- */
  const PARAS = [
    '余生乾隆癸未冬十一月二十有二日，正值太平盛世，且在衣冠之家，居苏州沧浪亭畔，天之厚我，可谓至矣。东坡云：“事如春梦了无痕。”苟不记之笔墨，未免有辜彼苍之厚。',
    '因思《关雎》冠三百篇之首，故列夫妇于首卷，余以次递及焉。所愧少年失学，稍识之无，不过记其实情实事而已。若必考订其文法，是责明于垢鉴矣。',
    '余幼聘金沙于氏，八龄而夭。娶陈氏。陈名芸，字淑珍，舅氏心余先生女也。生而颖慧，学语时，口授《琵琶行》，即能成诵。四龄失怙，母金氏，弟克昌，家徒壁立。芸既长，娴女红，三口仰其十指供给，克昌从师，修脯无缺。',
    '一日，于书簏中得《琵琶行》，挨字而认，始识字。刺绣之暇，渐通吟咏，有<span class="hl-zhusha">“秋侵人影瘦，霜染菊花肥”</span>之句。',
    '余年十三，随母归宁，两小无嫌，得见所作，虽叹其才思隽秀，窃恐其福泽不深，然心注不能释，告母曰：<span class="selmark">“若为儿择妇，非淑姊不娶。”</span>母亦爱其柔和，即脱金约指缔姻焉。此乾隆乙未七月十六日也。',
    '是年冬，值其堂姊出阁，余又随母往。芸与余同齿而长余十月，自幼姊弟相呼，故仍呼之曰淑姊。时但见满室鲜衣，芸独通体素淡，仅新其鞋而已。见其绣制精巧，询为己作，始知其慧心不仅在笔墨也。',
    '其形削肩长项，瘦不露骨，眉弯目秀，顾盼神飞，唯两齿微露，似非佳相。<span class="wave">一种缠绵之态，令人之意也消。</span>',
    '索观诗稿，有仅一联，或三四句，多未成篇者。询其故，笑曰：“无师之作，愿得知己堪师者敲成之耳。”余戏题其签曰“锦囊佳句”，不知夭寿之机此已伏矣。',
    '是夜送亲城外，返已漏三下，腹饥索饵，婢妪以枣脯进，余嫌其甜。芸暗牵余袖，随至其室，见藏有暖粥并小菜焉。余欣然举箸，忽闻芸堂兄玉衡呼曰：“淑妹速来！”芸急闭门曰：“已疲乏，将卧矣。”',
    '玉衡挤身而入，见余将吃粥，乃笑睨芸曰：“顷我索粥，汝曰‘尽矣’，乃藏此专待汝婿耶？”芸大窘避去，上下哗笑之。余亦负气，挈老仆先归。',
    '自吃粥被嘲，再往，芸即避匿，余知其恐贻人笑也。至乾隆庚子正月二十二日花烛之夕，见瘦怯身材依然如昔，头巾既揭，相视嫣然。',
  ];
  const CHAPTERS = [
    ['卷一', '闺房记乐', '一'], ['卷二', '闲情记趣', '四十三'], ['卷三', '坎坷记愁', '七十九'],
    ['卷四', '浪游记快', '一二一'], ['卷五', '中山记历', '一九七'], ['卷六', '养生记道', '二五三'],
  ];
  const strip = (s) => s.replace(/<[^>]+>/g, '');
  // opts: marks(保留划线) | sel(显示选区) | tts(段落序号) | vertical(竖排引号)
  const paras = (from = 0, opts = {}) => {
    let out = '';
    for (let i = from; i < PARAS.length; i++) {
      let s = opts.marks ? PARAS[i] : strip(PARAS[i]);
      if (opts.sel && opts.marks) s = s.replace('class="selmark"', 'class="sel"');
      if (opts.vertical) s = s.replace(/“/g, '「').replace(/”/g, '」').replace(/‘/g, '『').replace(/’/g, '』');
      const cls = opts.tts === i ? ' class="tts-p"' : '';
      if (opts.tts === i) s = `<span class="tts">${strip(s)}</span>`;
      out += `<p data-i="${i}"${cls}>${s}</p>`;
    }
    return out;
  };

  /* ---------------- 书架（宣白 / 玄墨 共用结构） ---------------- */
  const BOOKS = [
    { t: '浮生六记', a: '沈复', tone: 'ink', p: '8%' },
    { t: '陶庵梦忆', a: '张岱', tone: 'splash', p: '未读' },
    { t: '人间词话', a: '王国维', tone: 'char', p: '64%' },
    { t: '世说新语', a: '刘义庆', tone: 'grey', p: '已读完' },
    { t: '东京梦华录', a: '孟元老', tone: 'zhu', p: '21%' },
    { t: '山海经', a: '佚名', tone: 'white', p: '未读' },
    { t: '聊斋志异', a: '蒲松龄', tone: 'char', p: '3%' },
    { t: '闲情偶寄', a: '李渔', tone: 'ink', p: '未读' },
    { t: '幽梦影', a: '张潮', tone: 'grey', p: '未读' },
  ];
  const splashScreen = () => `
    ${statusBar()}
    <img class="ink-img" src="${A}ink_wash_gradient.png" style="position:absolute;inset:0;width:100%;height:100%;object-fit:cover" alt="">
    <img class="ink-img" src="${A}ink_splash_blob.png" style="position:absolute;top:150px;left:40px;width:300px;opacity:calc(var(--ink-img-opacity)*.07)" alt="">
    <div style="position:absolute;top:196px;left:0;right:0;display:flex;justify-content:center;gap:22px">
      <div style="writing-mode:vertical-rl;font:14px/1 var(--f-kai);color:var(--text-2);letter-spacing:.5em;margin-top:120px">一匣墨香 · 万卷闲情</div>
      <div style="display:flex;flex-direction:column;align-items:center;gap:18px">
        <div style="writing-mode:vertical-rl;font:92px/1 var(--f-brush);letter-spacing:.04em">墨匣</div>
        ${seal4('墨匣藏书', 44)}
      </div>
    </div>
    <div style="position:absolute;bottom:46px;left:0;right:0;text-align:center;font:11px/1.8 var(--f-sans);color:var(--text-3);letter-spacing:.3em">本地书籍与漫画阅读器<br><span style="letter-spacing:.12em">InkBox · 泼墨</span></div>`;

  /* ---------------- 页面卷曲几何（仿真翻页核心算法） ----------------
     坐标系：页面左上角为原点，W×H；书脊在 x=0。
     C = 被拖动的页角（或右缘拖动点），P = 手指当前位置。
     折线 = C、P 连线的中垂线；折线外侧区域 B 沿折线镜像成为“书页背面”。 */
  const curl = (W, H, C, Pt) => {
    const dx = C.x - Pt.x, dy = C.y - Pt.y, d = Math.hypot(dx, dy);
    if (d < 0.5) return null;
    const n = { x: dx / d, y: dy / d }, M = { x: (C.x + Pt.x) / 2, y: (C.y + Pt.y) / 2 };
    const f = (p) => (p.x - M.x) * n.x + (p.y - M.y) * n.y;
    const rect = [{ x: 0, y: 0 }, { x: W, y: 0 }, { x: W, y: H }, { x: 0, y: H }];
    const clip = (sign) => {
      const out = [];
      for (let i = 0; i < 4; i++) {
        const a = rect[i], b = rect[(i + 1) % 4], fa = f(a) * sign, fb = f(b) * sign;
        if (fa <= 0) out.push(a);
        if ((fa < 0 && fb > 0) || (fa > 0 && fb < 0)) { const t = fa / (fa - fb); out.push({ x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t }); }
      }
      return out;
    };
    const Ap = clip(1), Bp = clip(-1), k = 2 * (M.x * n.x + M.y * n.y);
    return {
      A: Ap, B: Bp, M, n, d,
      m: [1 - 2 * n.x * n.x, -2 * n.x * n.y, -2 * n.x * n.y, 1 - 2 * n.y * n.y, k * n.x, k * n.y],
      ang: (Math.atan2(n.y, n.x) * 180) / Math.PI,
      depth: Math.max(1, ...Bp.map(f)),
    };
  };
  const poly = (pts) => (pts && pts.length >= 3 ? `polygon(${pts.map((p) => `${p.x.toFixed(1)}px ${p.y.toFixed(1)}px`).join(',')})` : 'polygon(0 0,0 0,0 0)');
  // 约束：页角绕书脊锚点运动，不可“撕离”书脊
  const constrain = (W, H, C, Pt) => {
    let p = { x: Pt.x, y: Pt.y };
    let vx = p.x, vy = p.y - C.y, r = Math.hypot(vx, vy);
    if (r > W) p = { x: (vx / r) * W, y: C.y + (vy / r) * W };
    const oy = C.y === 0 ? H : C.y === H ? 0 : null;
    if (oy !== null) {
      const D = Math.hypot(W, H); vx = p.x; vy = p.y - oy; r = Math.hypot(vx, vy);
      if (r > D) p = { x: (vx / r) * D, y: oy + (vy / r) * D };
    }
    return p;
  };
  // 生成卷曲层 HTML：under（下一页）、front（当前页）、flapInner（背面内容）
  const curlLayers = (W, H, g, frontHtml, underHtml, backHtml, leafCls = 'leaf') => {
    if (!g) return `<div class="${leafCls}">${frontHtml}</div>`;
    const sw = Math.min(64, g.d * 0.35);
    const strip = (w, bg) => `<div style="position:absolute;left:${g.M.x}px;top:${g.M.y}px;width:${w}px;height:3000px;transform-origin:0 0;transform:rotate(${g.ang}deg) translateY(-1500px);background:${bg}"></div>`;
    return `
      <div class="${leafCls}">${underHtml}</div>
      <div class="${leafCls}" style="clip-path:${poly(g.A)}">${frontHtml}</div>
      <div style="position:absolute;inset:0;clip-path:${poly(g.B)};pointer-events:none">${strip(sw, 'linear-gradient(90deg,rgba(0,0,0,.34),rgba(0,0,0,.12) 35%,transparent)')}</div>
      <div style="position:absolute;inset:0;filter:drop-shadow(-3px 1px 7px rgba(0,0,0,.22));pointer-events:none">
        <div class="${leafCls} flap" style="clip-path:${poly(g.B)};transform:matrix(${g.m.map((v) => v.toFixed(5)).join(',')});transform-origin:0 0">
          ${backHtml}
          ${strip(g.depth, 'linear-gradient(90deg,rgba(0,0,0,.20) 0%,rgba(0,0,0,.03) 16%,rgba(255,255,255,.28) 42%,rgba(255,255,255,.05) 70%,rgba(0,0,0,.08) 100%)')}
        </div>
      </div>`;
  };

  /* ---------------- 阅读器屏幕 ---------------- */
  const PHONE_BOOK = { top: 40, left: 8, right: 14, bottom: 24 }; // 仿真形态：书在屏幕中的位置
  const leafPage = (from, folio, o = {}) => `
    <div class="runhead">${o.head || '浮生六记 · 卷一'}</div>
    <div class="rd-text" style="position:absolute;top:54px;left:34px;right:24px;height:600px;overflow:hidden">${paras(from, o)}</div>
    <div class="folio">${folio}</div>
    <div class="spine-l"></div><div class="edge-shade-r"></div>`;
  const leafBack = (from) => `<div class="rd-text" style="position:absolute;top:54px;left:34px;right:24px;height:600px;overflow:hidden;opacity:.09">${paras(from)}</div>`;

  const ebookPage = (from, o = {}) => `
    <div class="rd rd-ebook">
      <div class="eb-head"><span>卷一 · 闺房记乐</span><span>浮生六记</span></div>
      <div class="eb-body rd-text">${paras(from, o)}</div>
      <div class="eb-foot"><span>27 / 312 · 8.6%</span><span>9:41</span></div>
      ${o.bookmark ? `<div class="ribbon" style="right:22px;height:46px"></div>` : ''}
    </div>`;

  const menuTop = (form) => `
    <div class="rd-top">
      <button class="icon-btn">${icon('back')}</button>
      <div class="tt"><b>浮生六记</b><span>卷一 · 闺房记乐</span></div>
      <button class="icon-btn">${icon('bookmark')}</button>
      <div class="seg" style="margin-left:2px"><span class="seg-ink" style="left:${form === 'ebook' ? 2 : 54}px;width:52px"></span>
        <button class="${form === 'ebook' ? 'on' : ''}" style="width:52px;padding:0">电子书</button><button class="${form === 'real' ? 'on' : ''}" style="width:52px;padding:0">仿真</button></div>
    </div>`;
  const menuBottom = (theme) => `
    <div class="rd-bottom">
      <div class="rd-prog"><span style="display:flex;align-items:center">${icon('chevL', 'xs')}上一卷</span>
        <div class="slider"><div class="track"></div><div class="fill" style="width:9%"></div><div class="thumb" style="left:9%"></div></div>
        <span style="display:flex;align-items:center">下一卷${icon('chevR', 'xs')}</span></div>
      <div class="dock">
        <span class="di on">${icon('toc')}目录</span><span class="di">${icon('type')}排版</span><span class="di">${icon('turn')}翻页</span>
        <span class="di">${icon(theme === 'xuanmo' ? 'sun' : 'moon')}${theme === 'xuanmo' ? '日读' : '夜读'}</span><span class="di">${icon('headphones')}听书</span>
      </div>
    </div>`;

  const settingsSheet = (form) => `
    <div style="position:absolute;inset:0;background:var(--scrim);z-index:34"></div>
    <div class="sheet">
      <div class="grab"></div>
      <div style="padding:8px 22px 0;font:11px/1 var(--f-sans);color:var(--text-3);letter-spacing:.3em">阅 读 形 态</div>
      <div class="form-cards">
        <div class="form-card ${form === 'ebook' ? 'on' : ''}"><span class="mini-ebook"></span><div class="fc-t"><b>电子书</b><span>平铺 · 极简<br>四种翻页可选</span></div>${form === 'ebook' ? `<span class="fc-seal">${seal('选', 20)}</span>` : ''}</div>
        <div class="form-card ${form === 'real' ? 'on' : ''}"><span class="mini-real"><i></i></span><div class="fc-t"><b>仿真</b><span>纸感 · 书口<br>卷曲翻页</span></div>${form === 'real' ? `<span class="fc-seal">${seal('选', 20)}</span>` : ''}</div>
      </div>
      <div class="sheet-tabs"><span class="on brush-u">排版</span><span>纸墨</span><span>翻页</span><span>手势</span></div>
      <div style="padding:8px 0 4px">
        <div class="row"><label>字号</label>
          <div style="display:flex;align-items:center;border:1px solid var(--line-strong);border-radius:4px;height:32px">
            <span style="width:40px;display:flex;justify-content:center;color:var(--text-2)">${icon('minus', 'sm')}</span><span style="width:42px;text-align:center;font:600 14px/32px var(--f-sans);border-left:1px solid var(--line);border-right:1px solid var(--line)">17</span><span style="width:40px;display:flex;justify-content:center;color:var(--text-2)">${icon('plus', 'sm')}</span></div>
          <span class="chip" style="margin-left:auto">思源宋体 ${icon('chevR', 'xs')}</span></div>
        <div class="row"><label>行距</label><div class="slider"><div class="track"></div><div class="fill" style="width:58%"></div><div class="thumb" style="left:58%"></div></div></div>
        <div class="row"><label>页边距</label><div class="slider"><div class="track"></div><div class="fill" style="width:40%"></div><div class="thumb" style="left:40%"></div></div></div>
        <div class="row" style="align-items:flex-start;padding-top:8px;min-height:70px"><label style="padding-top:10px">纸墨</label>
          <div style="display:flex;gap:16px">
            <span class="sw-col"><span class="swatch on" style="background:#fff"></span>宣白</span>
            <span class="sw-col"><span class="swatch" style="background:#f4f0e6"></span>素宣</span>
            <span class="sw-col"><span class="swatch" style="background:#e9efe9"></span>青瓷</span>
            <span class="sw-col"><span class="swatch" style="background:#2a2a28"></span>墨灰</span>
            <span class="sw-col"><span class="swatch" style="background:#111"></span>玄墨</span>
          </div></div>
        <div class="row"><label>翻页</label><div style="display:flex;gap:8px"><span class="chip on">卷曲</span><span class="chip">覆盖</span><span class="chip">滑动</span><span class="chip">滚动</span></div></div>
      </div>
      <div style="height:26px"></div>
    </div>`;

  const book = (inner, o = {}) => {
    const b = o.box || PHONE_BOOK;
    const st = `top:${b.top}px;left:${b.left}px;right:${b.right}px;bottom:${b.bottom}px`;
    return `<div class="book" style="${st}">
      <div class="hard" style="${o.decoOpacity != null ? `opacity:${o.decoOpacity}` : ''}"></div>
      <div class="stack-r" style="${o.decoOpacity != null ? `opacity:${o.decoOpacity}` : ''}"></div>
      <div class="stack-b" style="${o.decoOpacity != null ? `opacity:${o.decoOpacity}` : ''}"></div>
      ${inner}
      ${o.ribbon ? `<div class="ribbon" style="right:38px"></div>` : ''}
    </div>`;
  };

  const realPage = (o = {}) => {
    const W = 360 - PHONE_BOOK.left - PHONE_BOOK.right, H = 780 - PHONE_BOOK.top - PHONE_BOOK.bottom;
    let inner;
    if (o.curl) {
      const C = { x: W, y: H };
      const g = curl(W, H, C, constrain(W, H, C, o.curl));
      inner = curlLayers(W, H, g, leafPage(o.from ?? 0, '二十七', o), leafPage(4, '二十八'), leafBack(o.from ?? 0));
    } else if (o.vertical) {
      inner = `<div class="leaf">
        <div style="position:absolute;top:22px;right:22px;font:11px/1 var(--f-kai);color:var(--paper-text-2);letter-spacing:.3em">浮生六記 · 卷一</div>
        <div class="frame" style="top:44px;left:20px;right:18px;bottom:50px"></div>
        <div class="vert vert-grid" style="position:absolute;top:56px;left:31px;right:29px;bottom:61px;overflow:hidden;font-size:18px">${paras(0, { vertical: true })}</div>
        <div class="folio">二十七</div><div class="spine-l"></div></div>`;
    } else if (o.toc) {
      inner = `<div class="leaf"><div class="spine-l"></div>
        <div style="position:absolute;top:70px;left:0;right:0;text-align:center;font:700 26px/1 var(--f-kai);letter-spacing:.9em;padding-left:.9em">目录</div>
        <div style="position:absolute;top:112px;left:0;right:0;text-align:center;font:11px/1 var(--f-sans);color:var(--paper-text-2);letter-spacing:.3em">浮生六记 · 沈复 著</div>
        <div style="position:absolute;top:160px;left:40px;right:30px;display:flex;flex-direction:column;gap:26px">
          ${CHAPTERS.map((c, i) => `<div style="display:flex;align-items:baseline;gap:10px;font:16px/1 var(--f-kai);letter-spacing:.12em;color:${i === 0 ? 'var(--paper-text)' : 'var(--paper-text)'};position:relative">
            ${i === 0 ? `<span style="position:absolute;left:-18px;top:2px">${seal('阅', 13)}</span>` : ''}
            <span style="color:var(--paper-text-2);font-size:13px">${c[0]}</span><span style="${i === 0 ? 'font-weight:700' : ''}">${c[1]}</span>
            <span style="flex:1;border-bottom:1.5px dotted color-mix(in srgb,var(--paper-text) 30%,transparent);transform:translateY(-4px)"></span>
            <span style="font-size:13px;color:var(--paper-text-2)">${c[2]}</span></div>`).join('')}
        </div>
        <div style="position:absolute;bottom:64px;left:40px;right:30px;display:flex;justify-content:center;gap:34px;white-space:nowrap;font:14px/1 var(--f-kai);letter-spacing:.2em;color:var(--paper-text-2)">
          <span class="brush-u" style="color:var(--paper-text);font-weight:700">目录</span><span>书签 · 3</span><span>笔记 · 12</span></div>
        <div class="folio">目</div></div>`;
    } else {
      inner = `<div class="leaf" style="${o.leafStyle || ''}">${leafPage(o.from ?? 0, '二十七', o)}</div>`;
    }
    return `<div class="rd rd-real"><img class="ink-img desk-ink" src="${A}ink_mountains_wide.png" alt="">${book(inner, { ribbon: o.ribbon })}</div>`;
  };

  const readerScreen = (o = {}) => {
    const form = o.form || 'ebook';
    let s = statusBar({ immersive: !o.menu, dim: true });
    s += form === 'ebook' ? ebookPage(o.from ?? 0, o) : realPage(o);
    if (o.menu) s += menuTop(form) + menuBottom(o.theme);
    if (o.sheet) s += menuTop(form) + settingsSheet(form);
    return s;
  };

  // 形态切换分镜：t∈[0,1]（0 = 电子书，1 = 仿真）
  const morphScreen = (t) => {
    const ease = (x) => (x < 0.5 ? 4 * x * x * x : 1 - Math.pow(-2 * x + 2, 3) / 2);
    const g = ease(Math.min(1, Math.max(0, (t - 0.15) / 0.6)));
    const lerp = (a, b) => a + (b - a) * g;
    const box = { top: lerp(0, PHONE_BOOK.top), left: lerp(0, PHONE_BOOK.left), right: lerp(0, PHONE_BOOK.right), bottom: lerp(0, PHONE_BOOK.bottom) };
    const textOp = t < 0.25 ? 1 - t / 0.25 : t > 0.72 ? (t - 0.72) / 0.28 : 0;
    const ebOp = Math.max(0, 1 - t / 0.2);
    const realOp = Math.max(0, (t - 0.72) / 0.28);
    const deco = g;
    const body = t < 0.5
      ? `<div class="rd-text" style="position:absolute;top:${66 - box.top}px;left:${26 - box.left}px;right:${26 - box.right}px;height:630px;overflow:hidden;opacity:${textOp}">${paras(0)}</div>`
      : `<div class="rd-text" style="position:absolute;top:54px;left:34px;right:24px;height:600px;overflow:hidden;opacity:${textOp}">${paras(0)}</div>`;
    const leaf = `<div class="leaf" style="background-image:${deco > 0.05 ? 'var(--paper-fiber),var(--paper-tex)' : 'none'}">
      <div class="eb-head" style="position:absolute;top:${40 - box.top}px;left:26px;right:26px;font:11px/1 var(--f-sans);color:var(--paper-text-2);display:flex;justify-content:space-between;opacity:${ebOp}"><span>卷一 · 闺房记乐</span><span>浮生六记</span></div>
      <div class="runhead" style="opacity:${realOp}">浮生六记 · 卷一</div>
      ${body}
      <div class="folio" style="opacity:${realOp}">二十七</div>
      <div class="spine-l" style="opacity:${deco}"></div></div>`;
    return `${statusBar({ immersive: true })}<div class="rd rd-real" style="background:${deco > 0 ? 'var(--desk)' : 'var(--paper)'}">
      <img class="ink-img desk-ink" src="${A}ink_mountains_wide.png" style="opacity:calc(var(--ink-img-opacity)*.22*${deco})" alt="">
      ${book(leaf, { box, decoOpacity: deco, ribbon: false })}</div>`;
  };

  global.IK = { A, icon, statusBar, seal, seal4, cover, BOOKS, PARAS, CHAPTERS, paras, strip, splashScreen, curl, poly, constrain, curlLayers, leafPage, leafBack, ebookPage, realPage, readerScreen, morphScreen, menuTop, menuBottom, settingsSheet, book, PHONE_BOOK };
})(window);
