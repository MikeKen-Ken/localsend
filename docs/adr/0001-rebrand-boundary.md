# 0001. 对外全面换牌为 PulseDrop 并刻意保留底层兼容标识

在本次品牌独立与 UI 升级中，我们决定将全部对外可见的品牌名称、图标、Web 收发页、多语言文案与原生应用显示名全面替换为 **PulseDrop**，但刻意保留以下底层兼容标识符不变：通信协议路径 `/api/localsend/v2`、Android `applicationId`（`io.github.mikekenken.localsend`）、Windows 配置目录 `%APPDATA%\LocalSend\settings.json`、`ColorMode.localsend` 持久化枚举值与 Dart 内部包名 `localsend_app`，同时让应用内更新器按 `PulseDrop-*` 与 `LocalSend-*` 双前缀顺序兼容探测 GitHub Release 产物。这样做的核心原因，是确保本应用既能与仍在运行原版 LocalSend 的局域网设备无缝互通，又能让已安装旧版（v1.17.x）的用户平滑覆盖升级并无损继承原有设置、收藏设备与头像缓存。

## Considered Options

- **连同包名、配置路径与协议路径彻底重命名**：虽然能消除所有代码层的旧词，但会直接破坏与原版 LocalSend 设备的局域网协议互通，导致 Android 覆盖安装分裂为两个共存应用、Windows 老用户升级后配置丢失，且需要额外的旧版更新兼容迁移逻辑。

## Consequences

- 后续维护者在源码或配置文件中看到上述保留的 `localsend` 标识符时，不应将其视为“改名漏项”而擅自修改；若未来确实决定放弃与原版互通或需要更换包名，须先完成数据迁移策略设计并立新 ADR 替代本决策。
