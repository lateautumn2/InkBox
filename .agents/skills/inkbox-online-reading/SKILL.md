---
name: inkbox-online-reading
description: 为墨匣 InkBox 的 Flutter 应用实现或维护在线阅读、书源发现、Legado 与轻悦时光导入和引擎兼容，以及与之配套的四入口导航。
---

# 墨匣在线阅读开发

先读[开发规格](../../../docs/architecture/online_reading_dev_spec.md)中与当前任务相关的章节。界面改动对照[画板](../../../docs/design/ink_wash/boards.html)的 02 与 08–13、[可交互原型](../../../docs/design/ink_wash/prototype.html)和[主题规格](../../../docs/design/ink_wash/README.md)。

## 根据任务进入对应代码

- 导航从 `app/lib/core/navigation/app_router.dart` 入手。手机和宽屏都保持「书架 / 在线 / 发现 / 设置」。本地漫画进入书架的漫画分段，本地导入进入设置的导入标签。保留媒体详情和读者深链，验证已有导入历史跳转。在线列表始终展示全部已加入的书籍，四个菜单首页省去标题下的描述行。
- 书源导入保留 Legado JSON 与轻悦 JSON / HTML 的原始格式。以开发规格里链接的教程、官方示例与合集样本核对具体字段。预览只读取元数据，提交时保留稳定来源 ID 和关联书籍。引擎能力、规则错误与正常空结果各自有状态。
- 引擎改动先用原始格式 fixture 驱动。Legado 验证组合规则、基址、目录和正文分页。轻悦验证 WebView 函数的 JSON 字符串契约、初始化与源内桥接，区分标准发现与脚本驱动扩展控件。用隔离运行环境和源内 Cookie、缓存保证不同来源独立。
- 阅读接入查看 `BookContentLoader`、`BookReaderPage` 和 Drift 表。沿用现有分页、主题和阅读控件，给在线进度独立身份。检查预取、反向翻章、选章、缓存和换源失败后的回滚。保持本地文件加载、备份与 WebDAV 行为。

## 验证

使用固定响应或本地 fixture 跑两套引擎的导入、搜索、目录和正文。涉及导航时核对四入口、漫画分段、设置三标签、旧路由和本地导入跳转。运行仓库的 Flutter 检查，并记录验证过的上游版本、样例、目标平台及未接通的能力。
