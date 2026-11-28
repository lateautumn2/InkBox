# 在线阅读兼容性与验收记录

## 样例

| 书源 | 定义依据 | 固定响应覆盖 |
|---|---|---|
| Legado「163中文网」 | 书源生成示例仓库提交 2be0299，规则组合与解析参照 Legado 教程。[原始 JSON](https://github.com/Narylr350/book-source-creator-skill/blob/2be0299af2dd943bf3b7dfea4c79389424e14d3f/legado-book-source-generator/examples/pattern-css-pagination/book-source.json) · [规则教程](https://mgz0227.github.io/The-tutorial-of-Legado/Rule/source.html) | CSS 与默认选择器、正则替换后执行 JS、相对地址、目录与正文分页的页尾条件 |
| 轻悦时光「无错书吧」 | 合集 244 的 JSON 记录内嵌 HTML。函数及桥接契约参照官方提交 9275f48 与社区提交 b77001f。[书源记录](https://www.yckceo.com/qysg/shuyuan/content/id/244.html) · [官方契约](https://github.com/autobcb/qysg/blob/9275f48458f2e58a433481b5c6b15242752ac27f/README.md) · [社区桥接](https://github.com/oevery/qysg/blob/b77001fd0c7b79484b6b66db2e1c00cb880a8f68/src/app/bridge.ts) | WebView 初始化、源内 Cookie、HTTP 返回契约、搜索、详情、目录与文本正文 |

应用只从用户导入的定义执行书源。仓库中的可重复测试使用独立编写的格式样例和固定响应。样例页面与合集的可访问性和更新频率未纳入验收。

## 重跑

从 app 目录执行。

~~~sh
flutter analyze --no-fatal-infos
flutter test -r expanded
flutter run -d <android-device> -t tool/online_source_smoke.dart
~~~

Android 冒烟入口使用内存数据库，对两套引擎执行导入、搜索、目录、正文、换源失败回滚和离线续读。设备日志以 INKBOX_ONLINE_SMOKE_PASS 或 INKBOX_ONLINE_SMOKE_FAIL 标示结果。

## 环境

- Flutter 3.50.1 与 Dart 3.14.0 在 Windows 11 验证。Flutter 分析通过，保留 14 条已有信息级提示。55 项 Flutter 测试通过，覆盖本地阅读、导入、备份、旧库迁移和在线阅读回归。
- Pixel 8 模拟器运行 Android 15（API 35）及 Android System WebView 124.0.6367.219。两条原始定义以固定 HTTP 响应完成导入、搜索、详情、目录及正文。
- 设备核对了宣白、玄墨、在线书架、详情至阅读的返回栈、两类书源的检测状态，以及墨匣原生导入链接在冷启动和暖启动时的预览与覆盖提示。Widget 测试同时覆盖窄屏、宽屏、关闭琉璃、三种语言与旧路由。
- Windows 机器没有 Visual Studio 的桌面 C++ 工具链，因此 Windows 桌面包和系统文件选择框未做设备验收。iOS 与其他系统也未做设备验收。

## 兼容边界与阶段 3

| 能力 | 当前范围与待办 |
|---|---|
| WebView 与平台 | Android 提供独立临时 WebView。Windows 等平台可运行 Legado 无脚本规则，脚本执行与轻悦时光在这些平台显示不支持。实机性能、iOS 和其他平台 WebView 宿主仍待验证。 |
| 导入 | 支持网络、剪贴板、JSON 和 HTML 文件选择。Android 原生只注册 `inkbox://sources/import?src=…`，阅读和轻悦的原生协议作为可粘贴链接解析。扫码待阶段 3。 |
| Legado | 支持 CSS、常用默认选择器、XPath、JSONPath、回退 / 拼接 / 交错、正则替换、基础 JSON 请求选项、常见文本编码、纯规则 JS 和目录正文分页。有浏览器依赖的请求、动态请求脚本、Java 桥接、变量注入、复杂正则选择及个别选择器扩展需要逐源补样例。 |
| 轻悦时光 | 支持 JSON 字符串函数、标准发现分类、卷分隔和付费标记。Android 可在独立外部浏览器打开类型 1 的网页。类型 2–4 的脚本控件、外部脚本、模块、登录、付费和图片动作仍待适配。 |
| 书源网络 | 来源请求使用公共 HTTP(S) 的 80/443 端口和 IPv4 地址，限制重定向步数、耗时和单次返回大小。Cookie、脚本状态及桥接缓存按书源隔离在本机内存。外部浏览器独立于书源宿主。 |
| 在线数据 | 目录、正文缓存和进度按书源定义版本隔离。换源时对正文可核实一致的当前章迁移位置与书签，其余书签保存在原来源的独立位置。更新检查、批量同步与备份版本化、未对齐书签的跨源展示待阶段 3。 |
| 媒体与主题 | 当前筛选文字作品。在线漫画、听书和短剧待对应样例。琉璃开关与 Flutter 可读的系统高对比、禁用动画状态提供实面降级。平台专用降低透明度信号、实机滚动性能和完整水墨稿细节继续验收。 |
