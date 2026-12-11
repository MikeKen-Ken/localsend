# Issue Tracker: Local Markdown

本仓库的 Issue 与 Spec 作为 Markdown 文件保存在 `.scratch/` 目录下。

## 操作约定

- 每个功能对应一个独立目录：`.scratch/<feature-slug>/`
- Spec 文件为 `.scratch/<feature-slug>/spec.md`
- 实现 Ticket 为单 Ticket 单文件：`.scratch/<feature-slug>/issues/<NN>-<slug>.md`，从 `01` 开始编号，绝不把所有 Ticket 混写进同一个文件
- Triage 状态记录在每张 Issue 文件顶部附近的 `Status:` 行中（各角色字符串见 `triage-labels.md`）
- 评论与讨论历史追加到文件末尾的 `## Comments` 标题下

## 当 Skill 要求“publish to the issue tracker”时

在 `.scratch/<feature-slug>/` 下创建新文件（如目录不存在则一并创建）。

## 当 Skill 要求“fetch the relevant ticket”时

读取所引用路径对应的文件。用户通常会直接传入文件路径或 Issue 编号。

## Wayfinding 操作约定

供 `/matt-in-wayfinder` 使用。**Map** 是一个文件，每张 Ticket 对应一个独立的 **Child** 文件。

- **Map**：`.scratch/<effort>/map.md`（正文存放 Notes / Decisions-so-far / Fog）。
- **Child ticket**：`.scratch/<effort>/issues/NN-<slug>.md`，从 `01` 开始编号，正文写明待解问题。`Type:` 行记录 Ticket 类型（`research` / `prototype` / `grilling` / `task`）；`Status:` 行记录 `claimed` / `resolved`。
- **Blocking**：在顶部附近写一行 `Blocked by: NN, NN`。当它列出的每一个文件都已标记为 `resolved` 时，该 Ticket 即处于 Unblocked 状态。
- **Frontier**：扫描 `.scratch/<effort>/issues/` 中所有尚未解决、无阻塞且未认领的文件，按编号顺序取第一项。
- **Claim**：写入 `Status: claimed` 并保存，然后再开展工作。
- **Resolve**：在 `## Answer` 标题下追加答案，将状态置为 `Status: resolved`，然后在 `map.md` 的 Decisions-so-far 中追加一条 Context Pointer（摘要 + 链接）。
