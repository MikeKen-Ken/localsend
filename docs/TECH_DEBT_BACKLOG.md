# 技术债与后续演进待办（Tech Debt Backlog）

本文档记录在 PulseDrop 品牌重塑与 UI 升级体检中发现的底层技术现状与优化项。其中低风险高收益项已在本轮顺带解决，其余涉及原生构建、停更依赖替换与高回归风险的改造统一沉淀于此，留待后续独立迭代逐项推进。

## 已纳入本轮顺带解决（2 项）

1. **CI 与本地工具链版本漂移修复**
   - 现状：`.fvmrc` 已使用 Flutter `3.38.10` 且 `app/rust/Cargo.toml` 已启用 Rust `edition = "2024"`（需 Rust `1.85+`），但 `.github/workflows/release.yml` 仍固定在 Flutter `3.35.6` 与 Rust `1.84.1`。
   - 处置：本轮同步更新 `.github/workflows/release.yml` 至 `3.38.10` / `1.91.0`。

2. **内置 Web 收发页（`app/assets/web/`）视觉升级**
   - 现状：零构建原生 HTML/CSS/ES5 JS（包体轻量无需 Node 构建链），但样式仍为早期 LocalSend 绿色模板。
   - 处置：保持零构建方案与 `/api/localsend/v2` 接口路径不变，本轮同步换牌为 PulseDrop 并升级为科技青蓝明暗双色现代样式。

---

## 延后至后续专项迭代（4 项）

### 1. Android SDK 升级至 API 35/36 与 16KB 页大小适配
- **现状**：`app/android/app/build.gradle` 与 `app/android/build.gradle` 当前锁定 `compileSdkVersion 34`、`targetSdkVersion 34`，并在 `subprojects` 强制覆盖 `buildToolsVersion "34.0.0"`。
- **风险与阻断**：受限于已停更的 `device_apps` 插件编译依赖，直接拉高 SDK 可能引发老插件资源/API 兼容报错；同时 Google Play 与新 Android 设备逐步要求目标 API 35+ 及原生 `.so`（含 Rust 编译产物）16KB Page Size 对齐。
- **建议路径**：先剥离 `device_apps` 依赖（见第 3 项），再将 `compileSdk`/`targetSdk` 升级至 35/36，并核查 NDK 与 Rust 构建的 16KB ELF 对齐参数及 Edge-to-Edge 系统栏适配。

### 2. 替换停更包：`flutter_markdown` 与 `bitsdojo_window`
- **现状**：
  - `flutter_markdown` 官方已停止维护，目前仅在 `app/lib/pages/changelog_page.dart` 使用。
  - 桌面端同时混用了已停更的 `bitsdojo_window`（`init.dart`、`tray_helper.dart`、`custom_basic_appbar.dart`、`MoveWindow`）与活跃维护的 `window_manager`。
- **建议路径**：将 `changelog_page.dart` 迁移至维护活跃的替代包（如 `flutter_markdown_plus` 或轻量原生解析）；将窗口拖拽、尺寸记忆与显示控制全面收拢到 `window_manager` 单一依赖，移除 `bitsdojo_window`。

### 3. 清理 `pubspec.yaml` 中的私有 Git `dependency_overrides`
- **现状**：`app/pubspec.yaml` 对 `device_apps`、`pasteboard` 与 `permission_handler_windows` 使用了特定 Commit 的私有 Git 覆盖（其中 `device_apps` 也是卡住 Android `compileSdk 34` 的历史原因）。
- **建议路径**：用轻量原生 Android Kotlin `MethodChannel` 替代 `device_apps`（获取已安装应用列表与图标，仅几十行原生代码）；评估升级官方维护版 `pasteboard` / `super_clipboard`，逐步消除私有 Git 分支绑定。

### 4. 桌面端一体化无边框自定义标题栏
- **现状**：Windows 端目前依赖默认系统标题栏与局部 `MoveWindow()`，视觉一体感仍有提升空间。
- **建议路径**：在完成第 2 项彻底迁移至纯 `window_manager` 后，为 Windows / Linux / macOS 统一实现可隐藏原生边框的一体化定制标题栏与窗口控制按钮。
