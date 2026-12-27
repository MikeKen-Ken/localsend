# 上线前待改账本（Release Ledger）

> 状态流转：`Open`（待处理） → `Resolved`（已销账，保留作发布 Changelog）；仅用户明确批准延期时才记为 `Deferred`。

## 待处理（Open）

### P0 阻断上线

### [REL-001] Stage 2 切换 Windows 主程序与 MSIX Helper 为 `pulsedrop.exe`
- **级别**：P0 阻断上线
- **执行方**：AI
- **来源**：用户交代
- **记录日期**：2026-12-27
- **原因**：Wave 0（Stage 1）为避免 `<= 1.19.6` 客户端自更新陷入无限循环或 ABI 崩溃，暂保留 `localsend_app.exe` 并先行下发支持识别 `pulsedrop.exe` / `localsend_app.exe` 及保护 `settings.json` 的新版自更新器；正式切换 `pulsedrop.exe` 属于 Stage 2 变更，须在 Stage 1 发布且客户端完成平滑过渡后再启用。
- **涉及位置**：`app/windows/CMakeLists.txt`、`app/windows/runner/Runner.rc`、`app/windows/localsend_app.exe.manifest`（替换为 `app/windows/pulsedrop.exe.manifest`）、`app/windows/install_msix_helper.ps1`、`app/windows/.gitignore`、`msix/AppxManifest.xml`、`msix/resources*.pri`、`scripts/compile_windows_msix_helper.ps1`、`scripts/compile_windows_msix_signed.ps1`、`scripts/compile_windows_msix_store.ps1`、`scripts/compile_windows_zip.ps1`、`scripts/verify_exe_signature.ps1`
- **上线改法**：**前提条件：必须确认上一版（Stage 1）已发布且用户客户端已完成平滑迁移版自更新器部署。** 将上述文件中的 `localsend_app` / `localsend_app.exe` / `localsend_msix_helper.msix` 切换为 `pulsedrop` / `pulsedrop.exe` / `pulsedrop_msix_helper.msix`，生成 `app/windows/pulsedrop.exe.manifest` 并移除 `app/windows/localsend_app.exe.manifest`，更新 `msix/AppxManifest.xml` 并重新编译 5 个 `msix/resources*.pri`。
- **验证方式**：执行 Windows 打包构建并确认输出为 `pulsedrop.exe` 与 `pulsedrop_msix_helper.msix`；实测从 Stage 1（`localsend_app.exe`）通过应用内自更新平滑升级至 Stage 2（`pulsedrop.exe`）后旧 exe/manifest/helper/Run/SendTo 清理迁移正常且 `settings.json` 保留完整。

### [REL-002] Stage 2 更新 Inno Setup 安装包脚本与旧卸载项迁移
- **级别**：P0 阻断上线
- **执行方**：AI + 人工
- **来源**：AI 主动发现
- **记录日期**：2026-12-27
- **原因**：当前 `scripts/compile_windows_exe-inno.iss` 仍使用原版 LocalSend 的 `AppId={{00809252-FEC6-448E-83B4-E7F55AE7E47D}}`、`localsend_app.exe`、`localsend_msix_helper.msix` 以及硬编码本地路径 `D:\inno` / `D:\inno-result`；若 Stage 2 直接更换 `AppId` 而不处理旧安装项，会导致控制面板/设置中出现重复卸载项且残留旧 `localsend_app.exe`。
- **涉及位置**：`scripts/compile_windows_exe-inno.iss:3-43,72-89`
- **上线改法**：在 Stage 2 切换品牌与新 `AppId` 时同步更新 `MyAppName`、`MyAppExeName`、`MyAppMsixHelper`，在 `[Code]` / `[InstallDelete]` 段补充检测并静默清理同目录遗留 `localsend_app.exe`、`localsend_app.exe.manifest`、`localsend_msix_helper.msix` 与旧 `AppId` 卸载项迁移逻辑；并将 `D:\inno`、`D:\inno-result` 替换为可配置参数或相对/环境变量路径。
- **验证方式**：使用 Inno Setup 编译安装器，在已装有 Stage 1 版本的机器上覆盖安装后确认仅保留单一 PulseDrop 卸载项、旧 `localsend_app.exe` 已清理且用户设置未丢失。

### P1 上线前建议改

### [REL-003] 签发自有 Windows 代码签名证书并替换上游证书引用
- **级别**：P1 上线前建议改
- **执行方**：人工 + AI
- **来源**：AI 主动发现
- **记录日期**：2026-12-27
- **原因**：`scripts/compile_windows_msix_signed.ps1` 仍引用上游 `../secrets/windows-tienisto.pfx` 与旧输出名 `localsend_app.msix`；且当前 `compile_windows_msix_helper.ps1` 生成的 `msix_helper.msix` 未签名，Windows 上执行 `Add-AppxPackage` 安装未签名 MSIX Helper 会失败。
- **涉及位置**：`scripts/compile_windows_msix_signed.ps1:12-14`、`scripts/compile_windows_msix_helper.ps1`、`app/windows/install_msix_helper.ps1`
- **上线改法**：人工申请/签发自有 Windows 代码签名证书（EV/OV 或受信任自签方案）并接入 CI/本地发布签名流程，更新 `compile_windows_msix_signed.ps1` 移除上游 `windows-tienisto.pfx` 引用及更新产物名称，并确保 MSIX Helper 包在分发前完成签名。
- **验证方式**：运行 `scripts/verify_exe_signature.ps1` 与 `Add-AppxPackage` 验证安装包与 MSIX Helper 签名有效且可正常注册。

### [REL-004] 清理或重构 `.github/workflows/winget.yml` 并对齐 `compile_apk.yml` 工具链版本
- **级别**：P1 上线前建议改
- **执行方**：AI
- **来源**：AI 主动发现
- **记录日期**：2026-12-27
- **原因**：`.github/workflows/winget.yml` 在任何 GitHub Release 发布时自动向 `LocalSend.LocalSend` 推送 WinGet PR，存在误触发上游清单风险；同时 `.github/workflows/compile_apk.yml` 仍固定 `FLUTTER_VERSION: "3.35.6"` 与 `RUST_VERSION: "1.84.1"`，与主力流水线（`3.38.10` / `1.93.1`）及弃用 `actions-rs/toolchain@v1` 不一致。
- **涉及位置**：`.github/workflows/winget.yml:1-13`、`.github/workflows/compile_apk.yml:12-13,68-73`
- **上线改法**：移除或禁用 `.github/workflows/winget.yml`（或改为指向自有 WinGet 包标识并手动触发）；将 `compile_apk.yml` 的 Flutter/Rust 版本升级至 `3.38.10` / `1.93.1` 并迁移为 `dtolnay/rust-toolchain@master`。
- **验证方式**：检查 `.github/workflows/` 确认 release 事件不再向 `LocalSend.LocalSend` 提交 WinGet 更新；手动触发 `compile_apk.yml` 构建通过。

## 延期暂留（Deferred）

<!-- 仅记录用户明确批准本轮上线暂不处理的条目，需注明理由与复查时点 -->

## 已销账（Resolved / Changelog）

| ID | 事项 | 处理日期 | 执行方 | 处理摘要与验证结果 |
| :--- | :--- | :--- | :--- | :--- |
