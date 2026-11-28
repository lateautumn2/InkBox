/* =====================================================================
   墨匣 InkBox ·「泼墨」在线阅读与书源 —— 屏幕库（在 inkwash.js 之后加载，扩展 window.IK）
   分节：数据 · 导航坞 · 在线书架与搜索 · 书源发现 · 设置三标签 · 书源管理与导入 · 详情与阅读
   书源格式以 Legado（阅读 3.0）与轻悦时光官方说明为准；站点均为虚构演示，应用不内置任何真实书源。
   ===================================================================== */
(function (IK) {
  const { icon, seal, cover, statusBar } = IK;

  /* ---------- 数据：书源（lg = 阅读 Legado · qy = 轻悦时光；ty 为书源类型：0 文字 1 有声 2 漫画 4 短剧） ---------- */
  const SOURCES = [
    { n: '公版书库', u: 'gongban.example', e: 'lg', g: '公版', ms: 320, on: 1, ex: 1, lock: 0, ty: 0 },
    { n: '国学典藏', u: 'guoxue.example', e: 'qy', g: '公版', ms: 210, on: 1, ex: 1, lock: 0, ty: 0 },
    { n: '古籍文库', u: 'guji.example', e: 'lg', g: '古籍', ms: 480, on: 1, ex: 1, lock: 1, ty: 0 },
    { n: '开卷有益', u: 'kaijuan.example', e: 'qy', g: '综合', ms: 900, on: 1, ex: 0, lock: 1, ty: 0 },
    { n: '诗词雅集', u: 'shici.example', e: 'lg', g: '诗词', ms: 0, on: 0, ex: 1, lock: 0, ty: 0 },
    { n: '听雨有声', u: 'tingyu.example', e: 'lg', g: '有声', ms: 260, on: 0, ex: 0, lock: 0, ty: 1 },
    { n: '漫话堂', u: 'manhua.example', e: 'qy', g: '漫画', ms: 330, on: 0, ex: 0, lock: 0, ty: 2 },
  ];
  const TYPE_NAME = { 0: '文字', 1: '有声', 2: '漫画', 4: '短剧' };
  const ENG = { lg: { name: '阅读 · Legado', short: '阅' }, qy: { name: '轻悦时光', short: '轻' } };
  const eng = (e, off) => `<span class='eng ${e}${off ? ' off' : ''}'>${ENG[e].short}</span>`;

  /* ---------- 在线书架样例（公版名著；s 为 SOURCES 下标，up 为未读更新数） ---------- */
  const OBOOKS = [
    { t: '三国演义', a: '罗贯中', tone: 'ink', s: 0, last: '第一百二十回', up: 3, p: '42%', k: '历史' },
    { t: '红楼梦', a: '曹雪芹', tone: 'zhu', s: 1, last: '第一百二十回', up: 0, p: '未读', k: '古典' },
    { t: '西游记', a: '吴承恩', tone: 'char', s: 0, last: '第一百回', up: 0, p: '12%', k: '神魔' },
    { t: '水浒传', a: '施耐庵', tone: 'grey', s: 2, last: '第一百二十回', up: 1, p: '未读', k: '英雄' },
    { t: '聊斋志异', a: '蒲松龄', tone: 'white', s: 1, last: '卷十二', up: 0, p: '已读完', k: '志怪' },
    { t: '儒林外史', a: '吴敬梓', tone: 'splash', s: 0, last: '第五十六回', up: 0, p: '未读', k: '讽刺' },
    { t: '桃花扇', a: '孔尚任', tone: 'ink', s: 1, last: '第四十四出', up: 0, p: '未读', k: '戏曲' },
    { t: '牡丹亭', a: '汤显祖', tone: 'zhu', s: 1, last: '第五十五出', up: 2, p: '8%', k: '戏曲' },
    { t: '老残游记', a: '刘鹗', tone: 'char', s: 2, last: '第二十回', up: 0, p: '未读', k: '谴责' },
  ];

  /* ---------- 发现样例：阅读 = 分类按钮（名称::地址）· 轻悦 = getfinds 分组 ---------- */
  const LG_KINDS = ['热门', '四大名著', '史传', '诗词', '笔记小说', '志怪', '散文', '兵书'];
  const QY_FINDS = [
    { title: '排行榜', items: ['本日', '本周', '本月', '总榜'] },
    { title: '分类', items: ['小说', '传记', '国学', '诗词', '戏曲', '地理'] },
  ];

  /* ---------- 导航坞：书架 · 在线 · 发现 · 设置（漫画并入书架，导入并入设置的「导入」标签） ---------- */
  const NAV = [['shelf', '书架'], ['globe', '在线'], ['compass', '发现'], ['gear', '设置']];
  const dockNav = (on, style = 'position:absolute;left:16px;right:16px;bottom:18px;z-index:4') =>
    `<div class='dock' style='${style}'>${NAV.map(([ic, t], i) => `<span class='di${i === on ? ' on' : ''}' data-nav='${i}'>${icon(ic)}${t}</span>`).join('')}</div>`;
  const fadeB = `<div style='position:absolute;left:0;right:0;bottom:0;height:100px;background:linear-gradient(transparent,color-mix(in srgb,var(--bg) 50%,transparent) 60%,var(--bg) 84%);z-index:3'></div>`;
  const ibtn = (n, act = '') => `<button class='icon-btn' data-act='${act}'>${icon(n)}</button>`;
  const pageHead = (title, acts = '') => `<div class='pg-h'><h2>${title}</h2></div><div style='position:absolute;top:34px;right:12px;display:flex;gap:2px;z-index:4'>${acts}</div>`;
  const inkTop = (op = 0.5) => `<img class='ink-img' src='${IK.A}ink_mountains_wide.png' style='position:absolute;top:22px;right:-130px;width:380px;opacity:calc(var(--ink-img-opacity)*${op});-webkit-mask-image:linear-gradient(#000 55%,transparent);mask-image:linear-gradient(#000 55%,transparent)' alt=''>`;
  const searchBar = (txt, on) => `<div class='sbar glass'>${icon('search', 'sm')}<span style='${on ? 'color:var(--text)' : ''}'>${txt}</span><span class='go'>搜索</span></div>`;
  const shell = (on, body, o = {}) => `${statusBar()}${o.noInk ? '' : inkTop(o.ink)}${body}${fadeB}${dockNav(on)}`;
  /* ---------- 书架：书籍 / 漫画合一（漫画并入书架，底部不再单列入口） ---------- */
  const MANGAS = [
    { t: '三国连环画', a: '佚名', tone: 'ink', n: 24, up: 3 },
    { t: '山海经图说', a: '佚名', tone: 'char', n: 18, up: 0 },
    { t: '芥子园画传', a: '王概', tone: 'grey', n: 12, up: 0 },
    { t: '十竹斋画谱', a: '胡正言', tone: 'white', n: 16, up: 1 },
    { t: '聊斋图咏', a: '吕湘', tone: 'splash', n: 20, up: 0 },
    { t: '西游连环画', a: '佚名', tone: 'zhu', n: 36, up: 0 },
    { t: '水浒叶子', a: '陈洪绶', tone: 'ink', n: 40, up: 0 },
    { t: '红楼梦图咏', a: '改琦', tone: 'char', n: 50, up: 2 },
    { t: '百美新咏', a: '颜希源', tone: 'grey', n: 100, up: 0 },
  ];
  const localShelfScreen = (o = {}) => {
    const mg = o.kind === 'manga';
    const list = mg ? MANGAS : IK.BOOKS;
    const first = list[0];
    const cont = mg
      ? { k: '续 看', t: first.t, s: '第 7 话 · 共 24 话', w: '29%', b: '续看' }
      : { k: '续 读', t: first.t, s: '卷一 · 闺房记乐 · 第 27 页', w: '32%', b: '续读' };
    const sw = 48;
    const seg = `<div class='seg'><span class='seg-ink' style='left:${mg ? sw + 2 : 2}px;width:${sw}px'></span><button class='${mg ? '' : 'on'}' style='width:${sw}px;padding:0'>书籍</button><button class='${mg ? 'on' : ''}' style='width:${sw}px;padding:0'>漫画</button></div>`;
    const item = (b, i) => `<div data-act='${i === 0 ? (mg ? 'openmanga' : 'open') : ''}' style='cursor:pointer'><span class='cvw' style='width:97px'>${cover(b, 97)}${mg && b.up ? `<span class='cv-up'>${b.up}</span>` : ''}</span><div style='margin-top:8px;font:13px/1.2 var(--f-kai);letter-spacing:.06em;white-space:nowrap;overflow:hidden;text-overflow:ellipsis'>${b.t}</div><div style='margin-top:4px;font:10.5px/1 var(--f-sans);color:var(--text-3)'>${b.a} · ${mg ? `共 ${b.n} 话` : b.p}</div></div>`;
    return shell(0, `
      <div style='position:absolute;top:34px;right:12px;display:flex;gap:2px;z-index:4'>${ibtn('search', 'search')}${ibtn('plus', 'import')}</div>
      <div style='position:absolute;top:40px;left:22px;z-index:3;display:flex;align-items:center;gap:10px'><span style='font:44px/1 var(--f-brush);letter-spacing:.02em'>墨匣</span>${IK.seal4('墨匣藏书', 30)}</div>
      <div class='card glass' data-act='${mg ? 'openmanga' : 'open'}' style='position:absolute;top:100px;left:16px;right:16px;padding:14px;display:flex;gap:14px;align-items:center;cursor:pointer;z-index:2;border-radius:20px'>
        ${cover(first, 52)}
        <div style='flex:1;min-width:0'>
          <div style='font:11px/1 var(--f-sans);color:var(--text-3);letter-spacing:.3em'>${cont.k}</div>
          <div style='font:700 18px/1.2 var(--f-kai);letter-spacing:.1em;margin-top:7px'>${cont.t}</div>
          <div style='font:12px/1 var(--f-sans);color:var(--text-2);margin-top:7px'>${cont.s}</div>
          <div style='position:relative;height:3px;margin-top:11px'><div style='position:absolute;inset:1px 0;background:var(--line)'></div><div style='position:absolute;left:0;top:0;bottom:0;width:${cont.w};background:var(--accent);border-radius:2px'></div></div>
        </div>
        <button class='btn primary sm'>${cont.b}</button>
      </div>
      <div style='position:absolute;top:216px;left:16px;right:16px;display:flex;align-items:center;gap:12px;z-index:2;white-space:nowrap'>
        ${seg}
        <span class='tabs-b' style='gap:12px;font-size:13px;letter-spacing:.08em'><span class='on brush-u'>所有</span><span>在读</span><span>已读完</span></span>
        <span style='margin-left:auto;display:flex;align-items:center;gap:2px;font:12px/1 var(--f-sans);color:var(--text-2)'>${mg ? '默认漫画架' : '默认书架'}${icon('chevD', 'xs')}</span>
      </div>
      <div style='position:absolute;top:262px;left:16px;right:16px;display:grid;grid-template-columns:repeat(3,1fr);gap:18px;z-index:2'>${list.map(item).join('')}</div>`);
  };
  Object.assign(IK, { NAV, dockNav, fadeB, ibtn, pageHead, inkTop, searchBar, shell, MANGAS, shelfScreen: localShelfScreen });
  /* ---------- 在线阅读：在线书架 · 聚合搜索（引擎徽标：阅 = Legado，轻 = 轻悦时光） ---------- */
  const srcChips = (ids) => `<span style='display:inline-flex;gap:3px'>${ids.map((i) => eng(SOURCES[i].e)).join('')}</span>`;
  const coverChip = (i) => `<span class='cv-src'><span style='display:inline-flex;padding:2px;border-radius:5px;background:color-mix(in srgb,var(--surface) 92%,transparent)'>${eng(SOURCES[i].e)}</span></span>`;
  const ocover = (b, w = 97) => `<span class='cvw' style='width:${w}px'>${cover(b, w)}${coverChip(b.s)}${b.up ? `<span class='cv-up'>${b.up}</span>` : ''}</span>`;

  const onlineShelfScreen = () => shell(1, `
    ${pageHead('在线阅读', ibtn('funnel') + ibtn('plus', 'addsrc'))}
    <div data-act='search' style='position:absolute;top:78px;left:16px;right:16px;z-index:3'>${searchBar('搜书名 · 作者 · 全部书源', false)}</div>
        <div style='position:absolute;top:134px;left:22px;right:16px;display:flex;align-items:center;gap:6px;font:11px/1 var(--f-sans);color:var(--text-3);z-index:2'>${eng('lg')}阅读 4 源<span>·</span>${eng('qy')}轻悦 3 源<span>·</span>全部可用</div>
    <div style='position:absolute;top:162px;left:16px;right:16px;display:grid;grid-template-columns:repeat(3,1fr);gap:18px;z-index:2'>
      ${OBOOKS.map((b) => `<div data-act='open'>${ocover(b)}<div style='margin-top:8px;font:13px/1.2 var(--f-kai);letter-spacing:.06em;white-space:nowrap;overflow:hidden;text-overflow:ellipsis'>${b.t}</div><div style='margin-top:4px;font:10.5px/1 var(--f-sans);color:var(--text-3);white-space:nowrap;overflow:hidden;text-overflow:ellipsis'>${b.a} · ${b.p}</div></div>`).join('')}
    </div>
    <div class='glass' style='position:absolute;left:16px;right:16px;top:640px;z-index:3;border-radius:18px;padding:11px 14px;display:flex;align-items:center;gap:10px;font:12px/1.3 var(--f-sans)'>${icon('bolt', 'sm')}<span style='flex:1'>4 本有新章 · 上次检查 10:32</span><button class='btn ghost sm'>检查更新</button></div>`);

  const SRES = [
    { t: '三国演义', ct: '三国演义', a: '罗贯中', k: '历史 · 章回', last: '第一百二十回 · 归晋', tone: 'ink', ss: [0, 1, 2] },
    { t: '三国志', ct: '三国志', a: '陈寿', k: '史传', last: '魏书 · 卷三十', tone: 'char', ss: [2] },
    { t: '三国演义（毛评本）', ct: '毛评本', a: '毛宗岗', k: '评点', last: '第一百二十回', tone: 'zhu', ss: [0, 1] },
    { t: '三国志平话', ct: '平话', a: '佚名', k: '话本', last: '卷下', tone: 'grey', ss: [3] },
  ];
  const sres = (r) => `<div class='brow'>${cover({ tone: r.tone, t: r.ct }, 54)}<div class='mid'><div class='bt'>${r.t}</div><div class='bm'>${r.a} · ${r.k}<br>${r.last}</div><div style='display:flex;align-items:center;gap:8px;margin-top:7px'>${srcChips(r.ss)}<span class='tag'>${r.ss.length} 个书源</span></div></div><button class='btn ghost sm' data-act='addshelf'>加书架</button></div>`;

  const onlineSearchScreen = () => `${statusBar()}
    <div style='position:absolute;top:40px;left:6px;right:16px;display:flex;align-items:center;gap:4px;z-index:5'>${ibtn('back', 'back')}<div style='flex:1'>${searchBar('三国', true)}</div></div>
    <div class='rail' style='position:absolute;top:96px;left:16px;right:0;z-index:3'><span class='chip on'>全部</span><span class='chip'>${eng('lg')} 阅读</span><span class='chip'>${eng('qy')} 轻悦</span><span class='chip'>文字</span><span class='chip'>有声</span><span class='chip'>漫画</span></div>
    <div class='glass' style='position:absolute;top:140px;left:16px;right:16px;z-index:3;border-radius:18px;padding:12px 14px'>
      <div style='display:flex;align-items:center;gap:8px;font:12px/1 var(--f-sans)'><b style='font-weight:600'>搜索中</b><span style='color:var(--text-2)'>5 / 7 个书源 · 命中 14 本</span><span class='ms' style='margin-left:auto'>停止</span></div>
      <div class='prog2' style='margin-top:10px'><i style='width:71%'></i></div>
      <div style='display:flex;gap:12px;margin-top:10px;overflow:hidden;white-space:nowrap'>${SOURCES.slice(0, 3).map((s) => `<span class='ms'>${s.n} ${s.ms}ms</span>`).join('')}</div>
    </div>
    <div style='position:absolute;top:240px;left:16px;right:16px;z-index:2'>${SRES.map(sres).join('')}</div>
    <div class='glass' style='position:absolute;left:16px;right:16px;bottom:24px;z-index:3;border-radius:18px;padding:11px 14px;display:flex;align-items:center;gap:10px;font:12px/1 var(--f-sans)'><span class='tag warn'>失败</span><span style='flex:1;color:var(--text-2)'>诗词雅集 · 请求超时</span><span class='ms'>重试</span></div>`;

  Object.assign(IK, { srcChips, coverChip, ocover, onlineShelfScreen, SRES, sres, onlineSearchScreen });
  /* ---------- 书源发现：阅读 = exploreUrl 分类按钮（名称::地址）· 轻悦 = getfinds 分组（width：0 一行 3 个 · 1 一行 2 个 · 3 一行 1 个） ---------- */
  const srcPicker = (i) => `<div class='glass' data-act='pick' style='display:flex;align-items:center;gap:8px;height:38px;padding:0 14px;border-radius:19px;font:12.5px/1 var(--f-sans)'>${eng(SOURCES[i].e)}<b style='font-weight:600'>${SOURCES[i].n}</b><span class='ms'>${SOURCES[i].ms}ms</span><span style='margin-left:auto;display:flex'>${icon('chevD', 'xs')}</span></div>`;
  const findRow = (b) => `<div class='brow'>${cover(b, 54)}<div class='mid'><div class='bt'>${b.t}</div><div class='bm'>${b.a} · ${b.k}<br>${b.last}</div></div><button class='btn ghost sm' data-act='addshelf'>加书架</button></div>`;

  const discoverLgScreen = () => shell(2, `
    ${pageHead('书源发现', ibtn('funnel'))}
    <div style='position:absolute;top:76px;left:16px;right:16px;z-index:3'>${srcPicker(0)}</div>
    <div class='rail' style='position:absolute;top:124px;left:16px;right:0;z-index:3'>${LG_KINDS.map((k, i) => `<span class='chip${i === 1 ? ' on' : ''}'>${k}</span>`).join('')}</div>
    <div style='position:absolute;top:168px;left:16px;right:16px;z-index:2'>${OBOOKS.slice(0, 6).map(findRow).join('')}</div>`);

  const qyGroup = (g, cols, wv) => `<div style='margin-top:14px'><div class='lbl'>${g.title}<span class='tag' style='margin-left:8px;letter-spacing:0'>width ${wv}</span></div><div style='display:grid;grid-template-columns:repeat(${cols},1fr);gap:8px'>${g.items.map((t, i) => `<span class='chip${i === 0 && wv === 1 ? ' on' : ''}' style='justify-content:center;height:32px'>${t}</span>`).join('')}</div></div>`;

  const discoverQyScreen = () => shell(2, `
    ${pageHead('书源发现', ibtn('funnel'))}
    <div style='position:absolute;top:76px;left:16px;right:16px;z-index:3'>${srcPicker(1)}</div>
    <div style='position:absolute;top:120px;left:16px;right:16px;bottom:110px;overflow:hidden;z-index:2'>
      ${qyGroup(QY_FINDS[0], 2, 1)}${qyGroup(QY_FINDS[1], 3, 0)}
      <div class='lbl' style='margin-top:14px'>筛选控件<span class='tag' style='margin-left:8px;letter-spacing:0'>type 2 · 3 · 4</span></div>
      <div style='display:flex;gap:8px;align-items:center'><div class='inp' style='flex:1;min-height:36px'>年代<span style='margin-left:auto;display:flex'>${icon('chevD', 'xs')}</span></div><div class='inp ph' style='flex:1.2;min-height:36px'>关键词</div><button class='btn primary sm'>筛选</button></div>
      <div style='margin-top:10px'>${OBOOKS.slice(1, 3).map(findRow).join('')}</div>
    </div>`);

  Object.assign(IK, { srcPicker, findRow, discoverLgScreen, qyGroup, discoverQyScreen });
  /* ---------- 设置：通用 · 导入 · 书源 三标签（原「导入」页并入第二标签，不再占底部入口） ---------- */
  const settingsTabs = (on) => `<div class='tabs-b' style='position:absolute;top:74px;left:22px;right:16px;z-index:3'>${['通用', '导入', '书源'].map((t, i) => `<span class='${i === on ? 'on brush-u' : ''}' data-tab='${i}'>${t}</span>`).join('')}</div>`;
  const setRow = (ic, t, sub, tail) => `<div class='srow'><span style='width:34px;height:34px;border-radius:10px;background:var(--surface-2);display:flex;align-items:center;justify-content:center;flex:none'>${icon(ic, 'sm')}</span><div class='mid'><div class='nm'>${t}</div><div class='sub'>${sub}</div></div>${tail || icon('chevR', 'xs')}</div>`;
  const grp = (label, rows) => `<div class='lbl' style='margin-top:16px'>${label}</div><div class='glass group-card' style='border-radius:18px'>${rows.join('')}</div>`;
  const stat = (v, l) => `<div style='flex:1;text-align:center'><div style='font:700 18px/1 var(--f-sans)'>${v}</div><div style='margin-top:5px;font:11px/1 var(--f-sans);color:var(--text-3)'>${l}</div></div>`;

  const settingsGeneralScreen = () => shell(3,`
    ${pageHead('设置', ibtn('moon'))}
    ${settingsTabs(0)}
    <div style='position:absolute;top:112px;left:16px;right:16px;bottom:110px;overflow:hidden;z-index:2'>
      <div class='glass' style='border-radius:18px;padding:16px 8px;display:flex'>${stat(12, '本地书')}${stat(6, '在线书')}${stat(5, '已读完')}${stat('1280', '阅读分钟')}</div>
      ${grp('外观与语言', [setRow('moon', '主题与外观', '宣白 · 泼墨'), setRow('sliders', '琉璃', '浮层玻璃效果', "<span class='switch on'></span>"), setRow('globe', '语言', '简体中文')])}
      ${grp('阅读与同步', [setRow('headphones', '听书', '晓晓 · Edge 在线 · 1.0×'), setRow('toc', '目录规则', '已启用 5 / 8 条'), setRow('cloud', 'WebDAV 同步', '坚果云 · /InkBox'), setRow('import', '本地备份', '导出或导入书库 ZIP')])}
    </div>`);

  const impHist = [['EPUB', '浮生六记', '沈复 · 已在书架'], ['TXT', '陶庵梦忆', '张岱 · 已在书架'], ['PDF', '人间词话', '王国维 · 已归档']];
  const settingsImportScreen = () => shell(3,`
    ${pageHead('设置', ibtn('funnel'))}
    ${settingsTabs(1)}
    <div style='position:absolute;top:112px;left:16px;right:16px;bottom:110px;overflow:hidden;z-index:2'>
      <div style='display:flex;gap:10px'>
        <div class='glass' data-act='pickfile' style='flex:1;border-radius:16px;padding:14px;display:flex;align-items:center;gap:8px;font:600 13px/1 var(--f-sans)'>${icon('import', 'sm')}选择本地文件</div>
        <div class='glass' data-act='scan' style='flex:1;border-radius:16px;padding:14px;display:flex;align-items:center;gap:8px;font:600 13px/1 var(--f-sans)'>${icon('shelf', 'sm')}添加并扫描文件夹</div>
      </div>
      <div class='glass group-card' style='border-radius:18px;margin-top:12px'>${[['智能自动分类', '书籍与漫画自动归架', 1], ['覆盖重复导入', '同内容文件重新导入时覆盖', 0]].map(([t, s, o]) => `<div class='srow'><div class='mid'><div class='nm'>${t}</div><div class='sub'>${s}</div></div><span class='switch${o ? ' on' : ''}'></span></div>`).join('')}</div>
      <div style='display:flex;align-items:center;gap:8px;margin-top:12px'><span class='chip'>${icon('shelf', 'xs')} 监视文件夹 · 2</span><span class='chip'>支持格式</span><span class='chip' style='margin-left:auto'>${icon('swap', 'xs')} 重新扫描</span></div>
      <div class='lbl' style='margin-top:16px'>导入历史 · ${impHist.length}</div>
      <div class='glass group-card' style='border-radius:18px'>${impHist.map(([f, t, s]) => `<div class='srow'><span class='tag solid'>${f}</span><div class='mid'><div class='nm'>${t}</div><div class='sub'>${s}</div></div><span class='ms'>阅读</span></div>`).join('')}</div>
    </div>`);

  Object.assign(IK, { settingsTabs, setRow, grp, stat, settingsGeneralScreen, settingsImportScreen });
  /* ---------- 书源管理（设置 · 书源标签）与导入书源：阅读 Legado 与轻悦时光书源同列，导入时自动识别引擎 ---------- */
  const srcRow = (s) => {
    const bad = s.on === 0 && s.ms === 0;
    const lat = s.on ? `<span class='ms${s.ms > 600 ? ' slow' : ''}'>${s.ms}ms</span>` : bad ? `<span class='tag warn'>超时</span>` : `<span class='ms'>未启用</span>`;
    return `<div class='srow'>${eng(s.e, !s.on)}<div class='mid'><div class='nm'${s.on ? '' : ` style='color:var(--text-3)'`}>${s.n}${s.lock ? icon('lock', 'xs') : ''}${s.ty ? `<span class='tag'>${TYPE_NAME[s.ty]}</span>` : ''}</div><div class='sub'><span>${s.u}</span>${lat}${s.ex ? `<span class='tag'>发现</span>` : ''}</div></div><span class='switch${s.on ? ' on' : ''}' data-act='toggle'></span></div>`;
  };

  const settingsSourcesScreen = () => shell(3,`
    ${pageHead('设置', ibtn('funnel'))}
    ${settingsTabs(2)}
    <div style='position:absolute;top:112px;left:16px;right:16px;bottom:110px;overflow:hidden;z-index:2'>
      <div style='display:flex;gap:10px'><button class='btn primary' data-act='importsrc' style='flex:1;height:40px'>${icon('plus', 'sm')}导入书源</button><button class='btn ghost' style='flex:1;height:40px'>${icon('bolt', 'sm')}检测全部</button></div>
      <div style='display:flex;align-items:center;gap:6px;margin-top:12px;font:11px/1 var(--f-sans);color:var(--text-3)'>${eng('lg')}阅读 4<span>·</span>${eng('qy')}轻悦 3<span>·</span>已启用 4 / 7<span style='margin-left:auto'>失效 1</span></div>
      <div class='rail' style='margin-top:12px'><span class='chip on'>全部</span><span class='chip'>${eng('lg')} 阅读</span><span class='chip'>${eng('qy')} 轻悦</span><span class='chip'>已启用</span><span class='chip'>失效</span></div>
      ${grp('公版', [0, 1].map((i) => srcRow(SOURCES[i])))}
      ${grp('古籍', [srcRow(SOURCES[2])])}
      ${grp('诗词', [srcRow(SOURCES[4])])}
    </div>`);

  const impTypes = [['link', '网络链接', 1], ['clip', '剪贴板', 0], ['import', '本地文件', 0], ['qr', '扫码', 0]];
  const impPrev = [[0, 0], [1, 0], [2, 1]];
  const importSourceScreen = () => `${settingsSourcesScreen()}
    <div style='position:absolute;inset:0;background:var(--scrim);z-index:34'></div>
    <div class='sheet'>
      <div class='grab'></div>
      <div style='padding:8px 22px 0;display:flex;align-items:center;gap:10px'><b style='font:700 17px/1 var(--f-kai);letter-spacing:.2em'>导入书源</b><span class='tag'>自动识别引擎</span></div>
      <div style='display:grid;grid-template-columns:repeat(4,1fr);gap:8px;padding:14px 22px 10px'>${impTypes.map(([ic, t, on]) => `<div style='display:flex;flex-direction:column;align-items:center;gap:7px;padding:11px 0;border-radius:12px;border:${on ? '1.5px solid var(--accent)' : '1px solid var(--line-strong)'};font:11px/1 var(--f-sans)'>${icon(ic, 'sm')}${t}</div>`).join('')}</div>
      <div style='padding:0 22px'><div class='inp ph'>粘贴书源地址或 JSON</div><div class='ms' style='margin-top:8px;line-height:1.6'>支持 yuedu://booksource/importonline?src= 与 qread://import/auto?src= 一键导入链接</div></div>
      <div style='display:flex;align-items:center;gap:6px;padding:14px 22px 6px;font:11px/1 var(--f-sans);color:var(--text-3)'>识别到 3 个书源<span>·</span>${eng('lg')}2<span>·</span>${eng('qy')}1<span style='margin-left:auto'>已有 1 个，将覆盖</span></div>
      ${impPrev.map(([i, dup]) => { const s = SOURCES[i]; return `<div class='srow' style='padding:10px 22px'><span class='cbox on'>${icon('check', 'xs')}</span>${eng(s.e)}<div class='mid'><div class='nm'>${s.n}${dup ? `<span class='tag warn'>覆盖</span>` : ''}</div><div class='sub'><span>${s.u}</span></div></div></div>`; }).join('')}
      <div style='padding:12px 22px 28px'><button class='btn primary' style='width:100%;height:44px'>导入 3 个书源</button></div>
    </div>`;

  Object.assign(IK, { srcRow, settingsSourcesScreen, impTypes, importSourceScreen });
  /* ---------- 在线书籍详情 · 换源 · 在线阅读：来源、延迟、缓存状态一目了然 ---------- */
  const CH_ROWS = [['第一回 宴桃园豪杰三结义', 1], ['第二回 张翼德怒鞭督邮', 1], ['第三回 议温明董卓叱丁原', 1], ['第四回 废汉帝陈留践位', 0], ['第五回 发矫诏诸镇应曹公', 2]];
  const chRow = ([t, st]) => `<div class='srow' style='padding:11px 14px'><div class='mid'><div class='nm' style='font-weight:500'>${t}</div></div>${st === 1 ? `<span class='tag'>已缓存</span>` : st === 2 ? `<span class='tag solid'>购买</span>` : `<span class='ms'>在线</span>`}</div>`;

  const onlineDetailScreen = (b = OBOOKS[0]) => {
    const s = SOURCES[b.s];
    return `${statusBar()}${inkTop(0.35)}
    <div style='position:absolute;top:40px;left:6px;right:12px;display:flex;align-items:center;z-index:5'>${ibtn('back', 'back')}<span style='margin-left:auto;display:flex'>${ibtn('share')}${ibtn('more')}</span></div>
    <div style='position:absolute;top:96px;left:22px;right:22px;display:flex;gap:16px;z-index:3'>${ocover(b, 104)}
      <div style='flex:1;min-width:0;padding-top:4px'><div style='font:700 22px/1.2 var(--f-kai);letter-spacing:.1em'>${b.t}</div><div style='margin-top:8px;font:12.5px/1.5 var(--f-sans);color:var(--text-2)'>${b.a}</div><div style='display:flex;gap:6px;margin-top:10px;flex-wrap:wrap'><span class='tag'>${b.k}</span><span class='tag'>${TYPE_NAME[s.ty]}</span></div><div style='margin-top:10px;font:11.5px/1.5 var(--f-sans);color:var(--text-3)'>最新 ${b.last}</div></div>
    </div>
    <div class='glass' data-act='switchsrc' style='position:absolute;top:264px;left:16px;right:16px;z-index:3;border-radius:18px;padding:12px 14px;display:flex;align-items:center;gap:10px;font:12.5px/1 var(--f-sans)'>${eng(s.e)}<b style='font-weight:600'>${s.n}</b><span class='ms'>${s.ms}ms</span><span class='tag'>共 3 个来源</span><span style='margin-left:auto;display:flex;align-items:center;gap:4px;color:var(--text-2)'>${icon('swap', 'xs')}换源</span></div>
    <div style='position:absolute;top:326px;left:22px;right:22px;z-index:2;font:12.5px/1.8 var(--f-sans);color:var(--text-2);display:-webkit-box;-webkit-line-clamp:3;-webkit-box-orient:vertical;overflow:hidden'>章回体长篇历史小说，以魏蜀吴三国纷争为脉络，自黄巾起事写至三家归晋，人物众多，文笔雄浑。</div>
    <div style='position:absolute;top:404px;left:22px;right:22px;display:flex;align-items:center;z-index:2'><span style='font:700 15px/1 var(--f-kai);letter-spacing:.14em'>目录</span><span class='ms' style='margin-left:8px'>共 120 章 · 已缓存 3</span><span style='margin-left:auto;display:flex;gap:14px;font:12px/1 var(--f-sans);color:var(--text-3)'><span style='color:var(--text)'>正序</span><span>倒序</span></span></div>
    <div class='glass group-card' style='position:absolute;top:436px;left:16px;right:16px;z-index:2;border-radius:18px'>${CH_ROWS.map(chRow).join('')}</div>
    <div class='glass' style='position:absolute;left:16px;right:16px;bottom:22px;z-index:4;border-radius:22px;padding:10px;display:flex;gap:10px'><button class='btn ghost' style='flex:1;height:42px'>${icon('plus', 'sm')}加入书架</button><button class='btn primary' style='flex:1.4;height:42px'>开始阅读</button></div>`;
  };

  const swRows = [[0, '第一百二十回 · 归晋', ''], [1, '第一百二十回 · 归晋', ''], [2, '第一百一十八回', '落后 2 章']];
  const onlineSwitchScreen = () => `${onlineDetailScreen()}
    <div style='position:absolute;inset:0;background:var(--scrim);z-index:34'></div>
    <div class='sheet'>
      <div class='grab'></div>
      <div style='padding:8px 22px 4px;display:flex;align-items:center;gap:10px'><b style='font:700 17px/1 var(--f-kai);letter-spacing:.2em'>换源</b><span class='tag'>共 3 个来源</span><span class='ms' style='margin-left:auto;display:inline-flex;align-items:center;gap:3px'>${icon('bolt', 'xs')}重新测速</span></div>
      ${swRows.map(([i, last, lag]) => { const s = SOURCES[i]; return `<div class='srow' style='padding:12px 22px'>${eng(s.e)}<div class='mid'><div class='nm'>${s.n}</div><div class='sub'><span>${last}</span><span class='ms'>${s.ms}ms</span></div></div>${i === 0 ? seal('选', 20) : lag ? `<span class='tag'>${lag}</span>` : `<span class='cbox'></span>`}</div>`; }).join('')}
      <div style='padding:12px 22px 28px;font:11px/1.6 var(--f-sans);color:var(--text-3)'>换源只替换章节来源，阅读进度与书签按章节名对齐。</div>
    </div>`;

  const SG = [
    '话说天下大势，分久必合，合久必分。周末七国分争，并入于秦。及秦灭之后，楚、汉分争，又并入于汉。汉朝自高祖斩白蛇而起义，一统天下，后来光武中兴，传至献帝，遂分为三国。',
    '推其致乱之由，殆始于桓、灵二帝。桓帝禁锢善类，崇信宦官。及桓帝崩，灵帝即位，大将军窦武、太傅陈蕃，共相辅佐。时有宦官曹节等弄权，窦武、陈蕃谋诛之，机事不密，反为所害，中涓自此愈横。',
    '建宁二年四月望日，帝御温德殿。方升座，殿角狂风骤起。只见一条大青蛇，从梁上飞将下来，蟠于椅上。帝惊倒，左右急救入宫，百官俱奔避。须臾，蛇不见了。忽然大雷大雨，加以冰雹，落到半夜方止，坏却房屋无数。',
    '建宁四年二月，洛阳地震；又海水泛溢，沿海居民，尽被大浪卷入海中。光和元年，雌鸡化雄。六月朔，黑气十余丈，飞入温德殿中。秋七月，有虹现于玉堂；五原山岸，尽皆崩裂。种种不祥，非止一端。',
    '帝下诏问群臣以灾异之由，议郎蔡邕上疏，以为蜺堕鸡化，乃妇寺干政之所致，言颇切直。帝览奏叹息，因起更衣。曹节在后窃视，悉宣告左右；遂以他事陷邕于罪，放归田里。',
    '后张让、赵忠、封谞、段珪、曹节、侯览、蹇硕、程旷、夏恽、郭胜十人朋比为奸，号为“十常侍”。帝尊信张让，呼为“阿父”。朝政日非，以致天下人心思乱，盗贼蜂起。',
    '时巨鹿郡有兄弟三人，一名张角，一名张宝，一名张梁。那张角本是个不第秀才，因入山采药，遇一老人，碧眼童颜，手执藜杖，唤角至一洞中，以天书三卷授之。',
  ];
  // 在线阅读示例：渲染时临时换成《三国演义》第一回（公版）的书名与正文，渲染后还原
  const onlineBook = (fn) => {
    const keep = IK.PARAS.slice();
    IK.PARAS.splice(0, IK.PARAS.length, ...SG);
    try { return fn().split('浮生六记').join('三国演义').split('卷一 · 闺房记乐').join('第一回 · 宴桃园'); }
    finally { IK.PARAS.splice(0, IK.PARAS.length, ...keep); }
  };
  const onlineReaderScreen = (th = 'xuanmo') => `${onlineBook(() => IK.readerScreen({ form: 'ebook', menu: true, from: 0, theme: th }))}
    <div class='glass-ink' style='position:absolute;top:108px;left:50%;transform:translateX(-50%);z-index:31;display:flex;align-items:center;gap:8px;padding:8px 14px;border-radius:999px;font:11.5px/1 var(--f-sans);letter-spacing:.06em;white-space:nowrap'>${eng('lg')}公版书库<span class='ms' style='color:inherit;opacity:.7'>320ms</span><span style='opacity:.6'>·</span>缓存 3 / 120 章</div>`;

  Object.assign(IK, { CH_ROWS, chRow, onlineDetailScreen, swRows, onlineSwitchScreen, onlineReaderScreen, onlineBook, SG });

  Object.assign(IK, {
    SOURCES, TYPE_NAME, ENG, eng, OBOOKS, LG_KINDS, QY_FINDS,
  });
})(window.IK);
