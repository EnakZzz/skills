---
name: writing-greppable-code
description: Use when writing new code, or before delivering a coding task - keeps new code cheap for agents to locate by enforcing greppable names, bounded file size, and clean dependency direction, then runs a three-check acceptance pass over the current diff
---

# Writing Greppable Code

An agent's primary index is grep. Code that is friendly to grep is cheap for an
agent to work with.

This skill has two parts: read Part A before you write, run Part B before you
deliver.

## Part A — write-time guidance

Read this before you start writing. Get these six right and Part B usually
passes on the first try.

**1. Symbol names are globally unique and greppable** (acceptance rule)
`handle` `process` `data` `Manager` → grep returns forty lines of noise.
`resolveToolchainRoot` `parseIl2cppManifest` → grep returns one definition plus
real call sites.
Put the domain in the name, not just the role.

**2. One responsibility per file, bounded size** (acceptance rule)
A file's name must summarize its contents in one sentence. If you can't
summarize it, it does more than one thing.
Default limit is 250 lines — but don't shard one responsibility across three
files just to get under it.

**3. Dependencies flow one way, no cycles** (acceptance rule)
Cross-module access goes through the public entry point, never straight into
someone else's internal path.
A bidirectional dependency means the agent bounces back and forth while reading
and never finishes.

**4. Contracts separate from implementations**
Put types, interfaces, and traits in their own files, so an agent can read the
shape without reading the implementation.
This is the biggest token saver here — one Read gets every signature.

**5. Paths carry meaning**
Directory structure is itself a coarse index. Seeing the path should let an
agent predict the contents well enough to decide *not* to open the file.

**6. One discoverable entry point per module**
Each module gets one clear entry point. Scatter the entry points and the agent
is reduced to guessing with a repo-wide grep.

**What not to do:** do not write "for the agent" file-header summaries
(what / deps / used-by). They *will* drift, and a stale index costs more than no
index — the agent believes it and then goes the wrong way. Keep only structure a
machine can verify; keep no hand-written metadata.

## Part B — acceptance pass before delivery

Run this as you wrap up a task, before handing it back. It covers only the code
written in this task. It is not a health check on the existing tree.

### Step 1: determine scope

```bash
{ git diff --name-only HEAD; git ls-files --others --exclude-standard; } | sort -u
```

From that result, keep:

- every newly added file
- **substantially rewritten** existing files — the test: lines changed in this
  task ≥ 50% of the file's current total line count

```bash
# for each existing file, compare (added + deleted) against total lines
git diff --numstat HEAD -- "$f" | awk '{print $1+$2}'
wc -l < "$f"
```

Skip every other existing file. Old code enters scope only when this task
happens to be rewriting it.

If the scope is empty, pass and stop — there is nothing to check.

### Step 2: rule 1 — symbol names are greppable and unique

**Exclude first, then check.** Skip this and you will produce false positives in
any repository with history.

File-level exclusions (tests and generated code):

```bash
TESTPAT='(^|/)[^/]*([Tt]ests?|[Ss]pec)[^/]*/|\.(test|spec)\.|_test\.|(^|/)test_'
grep -vEi "$TESTPAT" | grep -vEi '/(generated|gen|vendor|node_modules|target|dist|build)/'
```

Match directory names by **containment**, not equality — `IntegrationTests/` and
`UnitTests/` both have to be excluded.

Symbol-level exclusions (names mandated by a language or framework, not checked):
`main` `new` `default` `index` `mod` `init` `__init__` `lib` `setup`

For each **public symbol added in this task** in the remaining files:

```bash
# DEF has no var / let / const - those are overwhelmingly local variables,
# not public symbols. It has no impl either - impl defines no new name.
DEF='(function|class|interface|enum|type|fn|def|struct|trait)'
NONSRC=":!*.md :!*.txt :!*.json :!*.yaml :!*.yml :!*.lock"
NOCOMMENT='grep -vE ":[0-9]+:\s*(//|#|\*|/\*)"'

# a) generic-name blacklist: the whole symbol name is just a role word.
#    -i is required, or Manager / Data slip through.
grep -nwiE "$DEF +(handle|process|manager|helper|util|data|info|common|base)" "$f" | eval $NOCOMMENT
# b) name collision: more than one definition site repo-wide is a fail
git grep --untracked -nwE "$DEF +$SYMBOL" -- . $NONSRC | eval $NOCOMMENT | wc -l
# c) name too generic: more than 30 whole-word hits is a fail
git grep --untracked -nw "$SYMBOL" -- . $NONSRC | wc -l
```

Hitting any one of a, b, or c is a **fail**.

**Use `git grep --untracked`, not `grep -r`.** Three reasons, each one learned
by running it:

- `grep -r` takes minutes on a large repository; `git grep` is sub-second
- `git grep` automatically skips build output listed in `.gitignore`
- without `--untracked`, the files added in this task are not scanned at all,
  which makes the rule vacuous

`$NONSRC` excludes markdown and other non-source files, or code snippets inside
documentation get counted as definition sites.
`$NOCOMMENT` drops comment lines, or a `struct data` mentioned in prose matches.

Three known limits, stated rather than hidden:

- a only matches "the entire symbol name is a role word". `DataManager` does not
  trigger a, though b or c usually catches it.
- Symbols defined with top-level `const` / `export const` are not checked.
  Putting `const` in `$DEF` counts every local constant as a definition — on a
  real repository that produced 35 false positives. Prefer under-reporting to
  over-reporting.
- b's definition detection is a keyword heuristic; definitions produced by
  metaprogramming or macros are missed.

### Step 3: rule 2 — one responsibility per file, bounded size

```bash
wc -l $FILES_IN_SCOPE
```

Default limit is **250 lines**. A project may override it with one line in its
own `CLAUDE.md`; if you find that line, use the project's value:

```
greppable: max-file-lines = 400
```

Exceeding the limit is not an automatic fail — first summarize the file's
responsibility in **one sentence**:

- Summary works (e.g. "resolves the toolchain root") → pass; the file is merely
  large
- You can't summarize it, or the summary needs an "and" to join two things →
  **fail**; split it along the responsibilities

Granularity has an optimum; smaller is not always better. Every Read has fixed
overhead, and over-splitting turns "read one file" into "hop seven times". Don't
shard one responsibility across three files to get the line count down.

### Step 4: rule 3 — dependencies flow one way, no cycles

For the import / use / require lines **added in this task** in the in-scope files:

```bash
# a) reaching inside a module: bypassing the public entry point for a private path
grep -nE "(import|from|require|use|include).*(/internal/|/private/|/_)" $FILES_IN_SCOPE
# b) direct two-way cycle: A references B and B also references A
A_STEM=$(basename "$A" | sed 's/\..*//'); B_STEM=$(basename "$B" | sed 's/\..*//')
grep -nw "$B_STEM" "$A" && grep -nw "$A_STEM" "$B"
```

A hit on a or b is a **fail**. Fixes: for a, go through the target module's
public entry point; for b, sink the shared part into a third place that both
sides depend on.

b detects **direct** two-way cycles only; it does not chase multi-hop cycles.
Full cycle detection across languages needs real dependency resolution, which is
outside the "zero dependencies, plain portable commands" boundary — that is a
stated capability limit, so don't pretend it's covered.

### Step 5: verdict

Report each rule separately, as "pass / fail + exact location":

```
Rule 1 naming       FAIL  src/app/data_manager.ts:2  `data` collides with src/legacy_data.ts:2
Rule 2 granularity  PASS
Rule 3 dependencies FAIL  src/app/reach_inside.ts:1  reaches into core/internal
```

Any fail means go back and fix it, then re-run steps 2–4.

**Waivers:** when a rule has a genuine exception, you may proceed without
changing the code — but you must **state explicitly** in the output which rule
is waived, where, and why. Silent skips are not allowed. An acceptance pass that
can be bypassed without a trace is not an acceptance pass.
