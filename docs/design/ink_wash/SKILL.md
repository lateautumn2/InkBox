---
name: inkbox-ink-wash-theme
description: 墨匣 InkBox「泼墨」主题的设计令牌、组件与使用规则（宣白 / 玄墨、琉璃液态玻璃层、电子书 / 仿真两种阅读形态）。为 InkBox 做 UI 设计、画板、原型，或把主题落地到 Flutter 时使用。
---

# 墨匣「泼墨」主题

纯白为纸，炭黑为墨，一点朱砂为印；浮层叠一层琉璃，纸面永远不透明。

## 文件（均在 `docs/design/ink_wash/`）

- `assets/inkwash.css`：设计令牌与全部组件样式；`assets/glass.css`：琉璃层，必须在其后加载
- `assets/inkwash.js`：`window.IK` 渲染库（图标、封面、各屏幕、`curl` 卷曲几何）
- `assets/online.css` 与 `assets/inkwash-online.js`：在线、发现、设置与书源流程的样式和屏幕
- `boards.html`（`?b=N` 单张渲染）与 `prototype.html`：设计图与可交互原型
- `README.md`：交付说明、交互规格、Flutter 落地映射
- [在线阅读开发规格](../../architecture/online_reading_dev_spec.md)：Flutter 导航、书源和阅读接入

## 导航

墨条坞和宽屏导航共用「书架 / 在线 / 发现 / 设置」。书架切换书籍与漫画，在线书架展示全部已加入书籍，设置承接「通用 / 导入 / 书源」。菜单一级页头只放标题和必要操作。`IK.dockNav()` 为四入口墨条坞，阅读菜单使用独立控件。

## 铁律

1. 灰阶只取八级：焦 `#111111`、浓 `#262626`、重 `#4A4A4A`、淡 `#8C8C8C`、清 `#D9D8D4`、浅 `#ECEBE7`、素宣 `#F7F6F2`、宣白 `#FFFFFF`。不引入新的灰。
2. 朱砂 `#B23A2E`（夜间 `#CF5A4B`）是唯一彩色，面积不超过 5%，只用于印章、书签丝带、选中印、当前导航点、危险操作。
3. 纸页、正文、封面、书式目录页一律不透明。玻璃只给浮层：墨条坞、阅读顶栏、进度卡、排版面板、目录抽屉、划词浮条、听书卡、提示胶囊。
4. 玻璃只用中性色，不染朱砂。
5. 夜间是墨与纸反相：只在 `[data-theme=xuanmo]` 下重定义令牌，不另写第二套样式；水墨图片统一加 `.ink-img`，夜间自动 `invert + screen`。
6. 一律用语义变量（`--bg --surface --text --accent --seal --paper`），不写死色值。
7. 页码用汉字「— 二十七 —」；标题用楷体，正文用宋体，界面用黑体。
8. 动效只有两条曲线：墨落 `--ease-ink`（出现、点击）与运笔 `--ease-brush`（切换、形变）；时长取 160 / 240 / 420 ms 三档。

## 琉璃配方

一块玻璃 = 折射 + 染色底 + 左上高光 + 受光边 + 双层投影。

- 类名：`.glass`（明玻璃）、`.glass-ink`（墨玉）；`.dock .rd-top .rd-prog .sheet .sel-bar` 已内置，不必再加类。
- 参数：`--lg-blur` 20（面板 30）、`--lg-sat` 1.7；明玻璃 `--lg-fill`、厚玻璃 `--lg-fill-hi`（.78）、墨玉 `--lg-ink`（日 .80 / 夜 .84）。
- 降级：系统 `prefers-reduced-transparency` 或节点属性 `data-glass=off` 时退回实面，blur 为 0。
- Flutter：同屏 `BackdropFilter` 不超过 3 个，各包 `RepaintBoundary`；设置里提供「琉璃」开关。
- 玻璃底下没有内容可折射时只是一块灰；展示玻璃先在其下放水墨图或正文，并给水墨图加渐隐蒙版，避免出现硬边。

## 两种阅读形态

- 电子书：平铺、零装饰，翻页可选 卷曲 / 覆盖 / 滑动 / 滚动。
- 仿真：书案 + 书壳 + 宣纸纹理 + 书脊阴影 + 书口厚度 + 朱砂丝带 + 卷曲翻页；平板横屏 ≥ 680dp 自动对页。
- 形态入口在阅读顶栏的分段控件；排版面板顶部常驻两张形态卡。

## 常用 API

- 屏幕：`IK.shelfScreen()`、`IK.splashScreen()`、`IK.readerScreen({ form, menu, sheet, toc, theme, from, marks, ribbon, curl: { x, y }, vertical })`
- 部件：`IK.cover(book, w)`、`IK.seal(txt, size, kind)`、`IK.seal4(chars, size)`、`IK.icon(name)`
- 卷曲几何：`IK.curl(W, H, C, P)` 加 `IK.curlLayers(...)`，折线为页角与手指的中垂线，可直接移植到 Flutter。

## 新增画板或页面的流程

1. 页面里依次加载 `inkwash.css`、`glass.css`，在线功能再加载 `online.css`，容器设置 `data-theme`。
2. 先用 IK 现有组件拼；缺的组件加进 `inkwash.js` 与 `inkwash.css`，不要内联一次性样式。
3. 画板追加到 `boards.html` 末尾，编号递增。
4. 重新导出 PNG：`msedge --headless=new --window-size=1600,1000 --virtual-time-budget=5000 --screenshot=...`，宣白、玄墨都要看图检查文字对比度。
5. 改了令牌或玻璃参数，同步更新 `README.md` 里的 Flutter 映射。

## 不要

- 不要给纸面、正文、封面上玻璃。
- 不要引入第二种强调色，不要用 Material 默认的蓝紫。
- 日间卡片不加重阴影，靠发丝描边或琉璃受光边。
- 示例正文使用公版文本，例如本地阅读的《浮生六记》和在线阅读的《三国演义》。
