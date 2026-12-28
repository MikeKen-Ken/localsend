# 上线前待改账本（Release Ledger）

> 状态流转：`Open`（待处理） → `Resolved`（已销账，保留作发布 Changelog）；仅用户明确批准延期时才记为 `Deferred`。

## 待处理（Open）

### P0 阻断上线

<!-- 暂无未清 P0 -->

### P1 上线前建议改

### [REL-003] 签发自有 Windows 代码签名证书并替换上游证书引用
- **级别**：P1 上线前建议改
- **执行方**：人工 + AI
- **来源**：AI 主动发现
- **记录日期**：2026-12-27
- **原因**：`scripts/compile_windows_msix_signed.ps1` 仍引用上游 `../secrets/windows-tienisto.pfx`；且当前 `compile_windows_msix_helper.ps1` 生成的 `pulsedrop_msix_helper.msix` 未签名，Windows 上执行 `Add-AppxPackage` 安装未签名 MSIX Helper 会失败（Inno 脚本已通过 `#ifdef EnableSignTool` / `#ifdef EnableMsixHelperInstall` 默认跳过，待证书就位后开启）。
- **涉及位置**：`scripts/compile_windows_msix_signed.ps1:12-14`、`scripts/compile_windows_msix_helper.ps1`、`app/windows/install_msix_helper.ps1`、`scripts/compile_windows_exe-inno.iss`
- **上线改法**：人工申请/签发自有 Windows 代码签名证书（EV/OV 或受信任自签方案）并接入 CI/本地发布签名流程，更新 `compile_windows_msix_signed.ps1` 移除上游 `windows-tienisto.pfx` 引用，确保 MSIX Helper 包在分发前完成签名，并在 Inno 编译时启用 `/DEnableSignTool` 与 `/DEnableMsixHelperInstall`。
- **验证方式**：运行 `scripts/verify_exe_signature.ps1` 与 `Add-AppxPackage` 验证安装包与 MSIX Helper 签名有效且可正常注册。

## 延期暂留（Deferred）

<!-- 仅记录用户明确批准本轮上线暂不处理的条目，需注明理由与复查时点 -->

## 已销账（Resolved / Changelog）

| ID | 事项 | 处理日期 | 执行方 | 处理摘要与验证结果 |
| :--- | :--- | :--- | :--- | :--- |
| REL-004 | 清理 `.github/workflows/winget.yml` 并对齐 `compile_apk.yml` 工具链版本 | 2026-12-27 | AI | 已删除 `.github/workflows/winget.yml`，消除 GitHub Release 事件误向上游 `LocalSend.LocalSend` 提交 WinGet PR 的风险；已将 `.github/workflows/compile_apk.yml` 的 `FLUTTER_VERSION` / `RUST_VERSION` 对齐至 `"3.38.10"` / `"1.93.1"`，并将 `actions-rs/toolchain@v1` 替换为 `dtolnay/rust-toolchain@master`（`toolchain: ${{ env.RUST_VERSION }}`）。通过检查 `.github/workflows/` 目录与 `git diff` 核验变更准确、`REL-001`~`REL-003` 保持 `Open`。 |
| REL-001 | Stage 2 切换 Windows 主程序与 MSIX Helper 为 `pulsedrop.exe` | 2026-12-28 | AI | 前置 Stage 1（`v1.19.8`）及 Wave 1–3（`v1.19.9`–`v1.19.11`）均已发布。已切换 `app/windows/{CMakeLists.txt,.gitignore,install_msix_helper.ps1,runner/Runner.rc}`、`app/windows/pulsedrop.exe.manifest`（删除旧 manifest）、`msix/AppxManifest.xml` 及全部打包脚本至 `pulsedrop` / `pulsedrop.exe` / `pulsedrop_msix_helper.msix` / `com.pulsedrop.app`；使用 Windows Kits `10.0.26100.0` `makepri.exe` 重编译 5 个 `msix/resources*.pri` 并 dump 复核零旧标识残留，实跑 `compile_windows_msix_helper.ps1` 成功打包 `pulsedrop_msix_helper.msix`（1,078,187 B）；待 PR 合入后由 `Push Build` 产出的 `PulseDrop-*-windows-x86-64.zip` 最终验收真实 Windows 构建。 |
| REL-002 | Stage 2 更新 Inno Setup 安装包脚本与旧卸载项迁移 | 2026-12-28 | AI | 已更新 `scripts/compile_windows_exe-inno.iss` 与 `scripts/compile_windows_exe.ps1`：更换为全新 `AppId={{ED53691C-D965-42EE-99A2-3B1E0209CE91}` 与 PulseDrop 标识，移除硬编码 `D:\inno` / `D:\inno-result` 改为参数化默认值；添加 `[InstallDelete]` 清理旧 exe/manifest/msix_helper，添加 `[Code]` 段仅在同目录匹配时清理旧 `AppId` 卸载项并迁移同目录 `Run` 自启键；条件化 `#ifdef EnableSignTool` / `#ifdef EnableMsixHelperInstall` 对接 `REL-003`。注：本机未安装 `iscc`，Inno 安装器实机编译需在装有 Inno Setup 的环境复验。 |
