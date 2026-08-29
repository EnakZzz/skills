---
name: writing-greppable-code
description: Use when writing new code, or before delivering a coding task - keeps new code cheap for agents to locate by enforcing greppable names, bounded file size, and clean dependency direction, then runs a three-check acceptance pass over the current diff
---

# Writing Greppable Code

Agent 的一级索引是 grep。让代码对 grep 友好，就是让它对 agent 便宜。

本 skill 有两部分：写之前读 Part A，交付之前跑 Part B。

## Part A — 写时指导

动手写之前读一遍。做到了这六条，Part B 通常一次通过。

**1. 符号名全局唯一、可 grep**（验收项）
`handle` `process` `data` `Manager` → grep 回来四十条噪音。
`resolveToolchainRoot` `parseIl2cppManifest` → grep 回来一条定义加真实引用。
名字里带上领域词，别只带角色词。

**2. 文件职责单一、粒度受控**（验收项）
文件名必须能一句话概括内容。概括不了就是职责不单一。
默认 250 行上限；但不要为压行数把一个职责劈成三片。

**3. 依赖方向单向、无环**（验收项）
跨模块只走公开入口，不直插别人的内部路径。
双向依赖意味着 agent 读代码时会来回打转，读不完。

**4. 契约与实现分离**
类型、接口、trait 单独成文件，让 agent 能只读形状、不读实现。
这是最省 token 的一条 —— 一次 Read 拿到全部签名。

**5. 路径即语义**
目录结构本身就是粗索引。看到路径就该能预判文件内容，从而决定不打开它。

**6. 模块入口单一可发现**
每个模块一个明确入口。入口散落，agent 就只能靠全仓 grep 猜。

**不要做的事：** 不要写「给 agent 看的」文件头摘要（what / deps / used-by）。
它必然 drift，而过期的索引比没有索引更贵 —— agent 会相信它，然后走错方向。
只留机械可校验的结构，不留手写元数据。

## Part B — 交付前验收

在任务收尾、交付之前执行。只管本次新写的代码，不体检历史代码。

### 步骤 1：确定范围

```bash
{ git diff --name-only HEAD; git ls-files --others --exclude-standard; } | sort -u
```

从结果中保留：

- 全部新增文件
- **大幅改写**的既有文件 —— 判定式：本次改动行数 ≥ 该文件当前总行数的 50%

```bash
# 对每个既有文件，取 (增+删) 与总行数比较
git diff --numstat HEAD -- "$f" | awk '{print $1+$2}'
wc -l < "$f"
```

其余既有文件一律跳过。历史代码只在本次正好要重写它时才纳入。

范围为空则直接通过，不必继续。

### 步骤 2：规则 1 —— 符号名可 grep 唯一

**先排除，再检查。** 漏掉这步会在任何存量仓库产生误报。

文件级排除（测试与生成代码）：

```bash
TESTPAT='(^|/)[^/]*([Tt]ests?|[Ss]pec)[^/]*/|\.(test|spec)\.|_test\.|(^|/)test_'
grep -vEi "$TESTPAT" | grep -vEi '/(generated|gen|vendor|node_modules|target|dist|build)/'
```

目录名要按**包含**匹配，不是相等匹配 —— `IntegrationTests/` `UnitTests/` 都得排掉。

符号级排除（语言或框架强制的名字，不参与检查）：
`main` `new` `default` `index` `mod` `init` `__init__` `lib` `setup`

对剩余文件中**本次新增的公开符号**，逐个检查：

```bash
# DEF 里没有 var / let / const —— 它们绝大多数是局部变量，不是公开符号。
# 也没有 impl —— impl 不定义新名字。
DEF='(function|class|interface|enum|type|fn|def|struct|trait)'
NONSRC=":!*.md :!*.txt :!*.json :!*.yaml :!*.yml :!*.lock"
NOCOMMENT='grep -vE ":[0-9]+:\s*(//|#|\*|/\*)"'

# a) 泛名黑名单：符号名整体就是一个角色词。必须用 -i，否则漏掉 Manager / Data
grep -nwiE "$DEF +(handle|process|manager|helper|util|data|info|common|base)" "$f" | eval $NOCOMMENT
# b) 同名定义撞车：全仓定义点 > 1 即判不过
git grep --untracked -nwE "$DEF +$SYMBOL" -- . $NONSRC | eval $NOCOMMENT | wc -l
# c) 名字太泛：全词命中 > 30 即判不过
git grep --untracked -nw "$SYMBOL" -- . $NONSRC | wc -l
```

命中 a、b、c 任意一条即为**不过**。

**必须用 `git grep --untracked`，不要用 `grep -r`。** 三个理由，每一个都是实测踩出来的：

- `grep -r` 在大仓库上会跑到分钟级；`git grep` 是亚秒级
- `git grep` 自动跳过 `.gitignore` 里的构建产物
- 少了 `--untracked`，本次新增的文件根本不参与检查，规则形同虚设

`$NONSRC` 排除 markdown 等非源码文件，否则文档里的代码片段会被算成一处定义。
`$NOCOMMENT` 滤掉注释行，否则散文里的 `struct data` 也会命中。

三处已知上限，写明而非掩盖：

- a 只匹配「符号名整体等于角色词」。`DataManager` 不触发 a，但通常会被 b 或 c 抓到。
- 顶层 `const` / `export const` 定义的符号不参与检查。把 `const` 放进 `$DEF` 会把每个局部常量都算成定义 —— 实测在真实仓库产生 35 条误报。宁可漏报，不可误报。
- b 的定义式检测是关键字启发式，元编程或宏生成的定义会漏报。

### 步骤 3：规则 2 —— 文件职责单一、粒度受控

```bash
wc -l $FILES_IN_SCOPE
```

默认上限 **250 行**。项目可在自己的 `CLAUDE.md` 中写一行覆盖，读到就用项目值：

```
greppable: max-file-lines = 400
```

超限文件不是自动判不过 —— 先用**一句话**概括该文件职责：

- 概括得出来（如「解析 toolchain 根目录」）→ 通过，行数只是体量大
- 概括不出来，或必须用「和」连接两件事 → **不过**，按职责拆开

粒度有最优值，不是越小越好：每次 Read 有固定开销，切太碎会把「读一个文件」变成「跳七次」。不要为了压行数把一个职责劈成三片。

### 步骤 4：规则 3 —— 依赖方向单向、无环

对范围内文件**本次新增的** import / use / require 行：

```bash
# a) 穿透模块内部：绕过公开入口直插私有路径
grep -nE "(import|from|require|use|include).*(/internal/|/private/|/_)" $FILES_IN_SCOPE
# b) 直接双向环：A 引用 B，且 B 也引用 A
A_STEM=$(basename "$A" | sed 's/\..*//'); B_STEM=$(basename "$B" | sed 's/\..*//')
grep -nw "$B_STEM" "$A" && grep -nw "$A_STEM" "$B"
```

a 或 b 命中即为**不过**。修法：a 改走目标模块的公开入口；b 把共用部分下沉到两者都依赖的第三处。

b 只检测**直接**双向环，不追多跳环路。跨语言做完整环检测需要真正的依赖解析，超出「零依赖、纯通用命令」的边界 —— 这是明确的能力上限，不要假装覆盖了。

### 步骤 5：判定

逐条输出，每条给「过 / 不过 + 具体位置」：

```
规则1 命名  不过  src/app/data_manager.ts:2  `data` 与 src/legacy_data.ts:2 同名定义
规则2 粒度  过
规则3 依赖  不过  src/app/reach_inside.ts:1  直插 core/internal
```

有「不过」就回去改，改完重跑步骤 2–4。

**豁免：** 某条确有合理例外时，允许不修改而继续，但必须在输出里**显式写出**豁免哪条、位置、以及理由。不允许静默跳过 —— 能被无声绕过的验收等于没有验收。
