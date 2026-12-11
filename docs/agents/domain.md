# Domain Docs

工程化 Skill 在探索代码库时应当如何消费本仓库的 Domain 文档。

## 开始探索之前先读这些文件

- 仓库根目录的 **`GLOSSARY.md`**，或
- 若仓库根目录存在 **`GLOSSARY-MAP.md`**：它指向按 Context 划分的多个 `GLOSSARY.md`，读取与当前主题相关的每一份。
- **`docs/adr/`**：读取触及你即将修改区域的 ADR。在多 Context 仓库中，同时检查 `src/<context>/docs/adr/` 下的 Context 级决策。

如果上述任何文件不存在，**静默继续**。不要报错提示缺失，也不要一上来就建议提前创建。`/matt-x-domain` Skill（可通过 `/matt-01-grill` 和 `/matt-x-arch` 触发）会在术语或决策真正敲定时按需延迟创建它们。

## 文件结构

单 Context 仓库（绝大多数仓库）：

```
/
├── GLOSSARY.md
├── docs/adr/
│   ├── 0001-event-sourced-orders.md
│   └── 0002-postgres-for-write-model.md
└── src/
```

多 Context 仓库（根目录存在 `GLOSSARY-MAP.md`）：

```
/
├── GLOSSARY-MAP.md
├── docs/adr/                          ← 系统级架构决策
└── src/
    ├── ordering/
    │   ├── GLOSSARY.md
    │   └── docs/adr/                  ← Context 级架构决策
    └── billing/
        ├── GLOSSARY.md
        └── docs/adr/
```

## 统一使用 Glossary 词汇

当你的输出命名某个领域概念时（Issue 标题、Refactor 提案、假设或测试名），必须使用 `GLOSSARY.md` 中定义的规范术语，不要漂移到 Glossary 明确排除的同义词。

如果你需要的概念还不在 Glossary 里，这是一个信号：要么你在生造项目不使用的黑话（需三思），要么存在真实的词典缺口（记下来交给 `/matt-x-domain` 处理）。

## 显式标出 ADR 冲突

如果你的输出与某份既有 ADR 相矛盾，必须显式指明而不是悄悄绕过：

> _与 ADR-0007（event-sourced orders）冲突，但值得重新讨论，因为……_
