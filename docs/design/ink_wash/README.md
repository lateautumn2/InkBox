# 墨匣 InkBox · 「泼墨」主题设计包

> 纯白为纸，炭黑为墨，一点朱砂为印；浮层叠一层「琉璃」液态玻璃，纸面永远不透明。

## 交付物

| 文件 | 说明 |
|---|---|
| `boards.html` | 13 张设计画板，`?b=N` 单独查看某一张 |
| `png/board1.png` 至 `png/board13.png` | 设计图导出，1600×1000 |
| `prototype.html` | 可交互原型，双击即开，无需构建 |
| `assets/inkwash.css` | 设计令牌与全部组件样式 |
| `assets/glass.css` | 琉璃层，必须在 `inkwash.css` 之后加载 |
| `assets/inkwash.js` | 共享渲染库 `window.IK`，含页面卷曲几何 |
| `assets/online.css`、`assets/inkwash-online.js` | 在线、发现、设置、详情和换源的样式与共享渲染 |
| `assets/*.png` | 4 张水墨素材：山水、泼墨、飞白、晕染底 |
| `SKILL.md` | 给后续 agent 的主题使用规则 |
| [在线阅读开发规格](../../architecture/online_reading_dev_spec.md) | Flutter 导航迁移、Legado 与轻悦时光书源，以及测试验收 |
| [在线阅读开发 skill](../../../.agents/skills/inkbox-online-reading/SKILL.md) | 正式开发时的入口和兼容验证流程 |

## 预览与导出

直接用浏览器打开 `prototype.html`。重新导出设计图（Windows，Edge 无头）：

```bash
MSYS_NO_PATHCONV=1 msedge --headless=new --hide-scrollbars --window-size=1600,1000 --virtual-time-budget=5000 --screenshot=png/board3.png "file:///E:/code/read/docs/design/ink_wash/boards.html?b=3"
```

## 画板目录

01 主题总览 · 02 启屏与书架 · 03 阅读·电子书形态 · 04 阅读·仿真形态 · 05 仿真·平板对页 · 06 阅读细节（划词 / 目录 / 听书） · 07 动效分镜 · 08 琉璃·液态玻璃层

09 在线书架与聚合搜索 · 10 两套书源的发现页 · 11 设置三标签 · 12 书源导入 · 13 在线详情、换源与阅读

## 四入口导航

- **书架**包含「书籍 / 漫画」分段。两类各有自己的书架和续读状态，「+」进入设置的「导入」标签。
- **在线**直接展示已加入的全部在线书籍。进度和更新数显示在单本书上，聚合搜索在独立页面。
- **发现**按所选书源展示分类及结果。Legado 与轻悦时光共用书源选择器，各自按原生规则渲染分类。
- **设置**包含「通用 / 导入 / 书源」三标签。原本地导入功能由「导入」承接，书源管理和导入预览在「书源」。

四个菜单首页的标题下省去描述行，让搜索、分段、标签或内容直接承接页头。

## 设计要点

**墨分五色 + 一点朱砂。** 全部灰阶只取焦、浓、重、淡、清、浅、素宣、宣白八级；朱砂 `#B23A2E`（夜间 `#CF5A4B`）是唯一彩色，只用于印章、书签丝带、选中与危险操作。

**宣白 / 玄墨。** 夜间不是另配一套色，而是墨与纸反相；水墨素材夜间自动 `invert + screen`。

**字体。** 品牌与标题用楷体系（LXGW WenKai），正文用思源宋体，界面用思源黑体；页码用汉字「— 二十七 —」。

**两种阅读形态。** 电子书：平铺满屏、零装饰、四种翻页。仿真：书案 + 精装书壳 + 宣纸纹理 + 书脊阴影 + 书口厚度 + 朱砂丝带 + 卷曲翻页。形态入口在阅读顶栏的分段控件，一触即换。

**琉璃层。** 只给浮层上玻璃：墨条坞、阅读顶栏、进度卡、排版面板、目录抽屉、划词浮条、听书卡、提示胶囊。一块玻璃 = 折射（blur 20 + saturate 1.7）+ 染色底 + 左上高光 + 受光边 + 双层投影。纸页、正文、封面一律不透明，玻璃只用中性色。系统「降低透明度」或 `data-glass="off"` 时退回实面。

## 交互规格

| 操作 | 行为 |
|---|---|
| 点按屏幕左 30% | 上一页 |
| 点按屏幕右 30% | 下一页；仿真形态自动播放一次 520ms 卷曲 |
| 点按中央 | 唤起 / 收起阅读菜单 |
| 菜单、面板、目录打开时点按页面 | 关闭浮层 |
| 仿真形态从右缘拖动 | 页角跟手卷起；按下点在上 1/3 从右上角卷，否则从右下角卷；松手越过中线 320ms 翻过，否则 240ms 回弹 |
| 顶栏分段「电子书／仿真」 | 切换阅读形态，一触即换 |
| 顶栏书签按钮 | 夹入 / 收起朱砂丝带 |
| 墨条坞「目录」 | 电子书形态为左侧玻璃抽屉，仿真形态为书式目录页 |
| 墨条坞「排版」 | 底部玻璃面板，顶部常驻两张形态卡 |
| 墨条坞「翻页」 | 在 卷曲 / 覆盖 / 滑动 间循环 |
| 墨条坞「夜读」 | 以点按处为圆心 600ms 墨晕扩散，切换宣白 / 玄墨 |
| 键盘 | `←` `→` 翻页，`Esc` 关闭浮层（仅桌面调试） |

动效曲线只有两条：墨落 `cubic-bezier(.22,.61,.36,1)`（出现、点击）与运笔 `cubic-bezier(.65,0,.35,1)`（切换、形变）；时长取 160 / 240 / 420 ms 三档。

## 原型 URL 参数

用于直达某个状态或无头截图：

`prototype.html?screen=reader&form=real&theme=xuanmo&menu=1&sheet=1&toc=1&page=2&bookmark=1&glass=0`

`screen` 取 `splash` / `shelf` / `online` / `osearch` / `discover` / `set` / `detail` / `reader`。`form` 取 `ebook` 或 `real`，`theme` 取 `xuan` 或 `xuanmo`。`menu`、`sheet`、`toc`、`bookmark` 取 1 或 0，`glass=0` 关闭琉璃。`curl=x,y` 在仿真形态下渲染指定指位的一帧卷曲。

| URL 查询 | 状态 |
|---|---|
| `?screen=shelf&kind=manga` | 书架的漫画分段 |
| `?screen=discover&eng=qy` | 轻悦发现，`eng=lg` 为 Legado |
| `?screen=set&tab=2&overlay=import` | 书源标签与导入预览，`tab=0/1/2` 对应通用、导入、书源 |
| `?screen=detail&overlay=switch` | 在线书籍详情与换源面板 |
| `?screen=reader&online=1&menu=1&theme=xuanmo` | 玄墨在线阅读与来源标识 |

## 原型未接入的部分

原型只覆盖主干，下列内容仅在设计图与规格中定义：素宣 / 青瓷 / 墨灰三种纸色（面板里点按只给提示）、滚动翻页、电子书形态的覆盖 / 滑动入场动效、长按划词浮条、听书播放、双指捏合切换形态、古籍竖排的交互、平板对页。

在线、发现和设置使用本地演示数据。导入、搜索、更新、检测、加入书架和换源在原型里演示页面与反馈，正式书源执行、数据持久化和网络验收见开发规格。

## 落地到 Flutter

**令牌。** 在 `InkBoxTokens` 里新增 宣白 / 玄墨 两个预设并设为默认，原 `inkWash` 槽位改作素宣；纸色枚举只在末尾追加，已存的下标不失效；阅读形态作为新字段追加到阅读设置末尾。

**琉璃参数需要重定。** 现有 `glassSurface` 为 `0xEB`（约 92% 不透明）、模糊 sigma 16，几乎看不出透明感。按设计改为：明玻璃 alpha 约 0.55、墨玉 alpha 约 0.80 / 0.84、厚玻璃约 0.78，sigma 取 20（面板 30）；新增 `glassInk`、`glassRimLight`、`glassRimDark`、`glassSpecular` 令牌。

**组件。** `FloatingCard(frosted: true)` 已有 `BackdropFilter`，在其上叠 `RadialGradient` 高光，并用 `CustomPainter` 以 `SweepGradient` 画 1px 受光边；墨条坞、顶栏、进度卡、面板、浮条、听书卡复用同一个玻璃容器。

**性能与降级。** 同屏 `BackdropFilter` 不超过 3 个，每个包 `RepaintBoundary`；设置里提供「琉璃」开关，低端机默认关，关闭时退回实面。

**卷曲翻页。** `IK.curl` 的几何（页角—手指中垂线、折线两侧裁剪、镜像矩阵）可直接移植：用 `Path` 裁剪加 `Matrix4` 镜像，折痕阴影用 `ShaderMask` 或 `CustomPainter` 渐变。

**古籍竖排。** Flutter 没有原生 `vertical-rl`，需要自绘排版，按 P2 处理。
