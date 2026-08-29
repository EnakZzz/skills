# Skills

Agent skills focused on one idea: **make code cheap for agents to find, at write time.**

> **Note on language:** the skill files themselves are written in Chinese. This README is bilingual — English summary first, Chinese detail below.

---

## English summary

Tools like code-graph indexers are *read-time compensation*: the code can be written any way at all, and a separate index is built afterwards to cope with it. These skills invert that — they constrain how code is written so that `grep` and `glob` are already a good enough index.

The design rule throughout: **only conventions that a machine can check make it into an acceptance rule.** No hand-written "what / deps / used-by" file headers — that metadata drifts, and a stale index is worse than no index, because the agent believes it and then goes the wrong way.

### Install

**Claude Code plugin** (managed, updates when this repo ships):

```bash
/plugin marketplace add EnakZzz/skills
```

Then:

```bash
/plugin install enakzzz-skills@enakzzz
```

**Or copy manually** into `~/.claude/skills/`:

```bash
git clone https://github.com/EnakZzz/skills.git && cp -r skills/skills/engineering/writing-greppable-code ~/.claude/skills/
```

---

## 中文说明

### 收录的 skill

#### `writing-greppable-code`

Agent 的一级索引是 grep。让代码对 grep 友好，就是让它对 agent 便宜。

真正消耗 token 的从来不是"没有依赖图"，而是三件事：**定位**（不知道该读哪个文件，grep 回来一堆噪音）、**铺垫**（为看懂一个函数被迫读进大量无关上下文）、**追链**（跨文件跟调用关系，每跳一次就是一次全量 Read）。

这个 skill 分两部分：

- **Part A 写时指导** —— 动手前读的六条规则（命名唯一可 grep、文件粒度、依赖方向、契约与实现分离、路径即语义、模块入口单一）
- **Part B 交付前验收** —— 对本次 diff 跑三条机械检查，逐条给「过／不过 + 具体位置」

**只管新代码，不体检历史代码。** 存量仓库里一次报几百条历史问题，用户第一反应就是关掉它。老代码只在本次正好要重写它时才纳入。

零依赖：只用 `git` / `grep` / `wc`，不绑定语言、不需安装任何东西。

### 这个 skill 和别的规范文档有什么不同

它的每条验收规则都在**真实仓库上跑过并修正过**，不是想当然写出来的。

开发时用一个受控夹具（精确埋 3 条违规 + 4 个假阳性对照）加一个真实的 1715 文件变更集做验证。结果是计划里写的命令有一半是错的，全部由实测暴露：

| 症状 | 修正 |
|---|---|
| 每个带 `impl` 块的 Rust 类型都被判撞车 | 定义关键字表移除 `impl` |
| 命令跑满 2 分钟超时 | `grep -r` → `git grep`，2min → 0.4s |
| 新增文件根本没参与检查 | 加 `--untracked` |
| 文档代码片段被算成定义 | 排除非源码路径 |
| `Manager` 漏报 | 黑名单匹配加 `-i` |
| **35 条误报**：`var process = ...` 等局部变量 | 定义关键字表移除 `var`/`let`/`const` |
| 注释里的 `struct data` 被命中 | 加注释行过滤 |
| `IntegrationTests/` 未被排除 | 目录名改为按包含匹配 |

最后收敛到：夹具 3 条违规精确命中，真实仓库 1061 个源文件**零误报**。

完整的设计取舍与验证记录见 [DESIGN.md](skills/engineering/writing-greppable-code/DESIGN.md)，夹具生成器见 [fixtures/setup-fixture.sh](skills/engineering/writing-greppable-code/fixtures/setup-fixture.sh)——可以自己跑一遍复验。

### 已知限制

写在这里，也写在 skill 里，不掩盖：

1. **顶层 `const` 定义的符号不参与检查。** 这是消除那 35 条误报的代价 —— 刻意选择漏报而非误报。
2. **只检测直接双向环**，不追多跳环路。跨语言完整环检测需要真正的依赖解析，超出「零依赖、纯通用命令」的边界。
3. **文件粒度规则有噪音。** 在一个整套构建系统迁移的变更集里，13% 的文件超过 250 行。正常规模任务约每 10 个文件出 1 个需要人判断；大规模迁移会有上百条待判。

### 配置

文件行数上限默认 250。项目可在自己的 `CLAUDE.md` 里写一行覆盖：

```
greppable: max-file-lines = 400
```

不引入额外配置文件。

---

## 致谢

仓库结构参考 [mattpocock/skills](https://github.com/mattpocock/skills)。

## License

MIT
