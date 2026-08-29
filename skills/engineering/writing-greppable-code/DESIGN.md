# writing-greppable-code — design notes

Date: 2026-08-29

## The problem

Solutions like codegraph and LSP indexes are **read-time compensation**: code can
be written any way at all, and a separate index is bolted on afterwards to cope
with it. This skill inverts that into a **write-time constraint** — make the code
itself easy to search as it is written.

What actually burns an agent's tokens is not "no graph". It is three things:

1. **Locating** — not knowing which file to read, and grep returning noise
2. **Scaffolding** — being forced to pull in a lot of unrelated context just to
   understand one function
3. **Chasing chains** — following call relationships across files, where every
   hop is another full Read

So the goal is not "generate metadata for the agent to read". The goal is to
**make grep and glob themselves a good enough index**.

## Key judgements

- **No hand-written metadata.** what/deps/used-by headers will drift, and a stale
  index costs more than no index — the agent believes it and then goes the wrong
  way.
- **Only mechanically checkable conventions.** A convention that can't be checked
  doesn't become an acceptance rule.
- **File granularity has an optimum; smaller is not better.** Every Read has
  fixed overhead, and over-splitting turns "read one file" into "hop seven
  times".
- **Don't generate noise.** Reporting hundreds of historical issues on the first
  run in an existing repository means the user's first reaction is to turn it
  off. Cover new code only.

## Form

A single skill, installed at the personal level:

```
~/.claude/skills/writing-greppable-code/
  SKILL.md
  DESIGN.md   <- this file
```

Not tied to a project, not tied to a language, no dependencies to install. Every
check uses only `grep` / `ls` / `wc` / `git`.

## Structure

### Part A — write-time guidance (read before writing, built in)

Six rules, each with one or two examples and counter-examples, no long essays.
The first three double as acceptance rules.

| # | Rule | Acceptance rule |
|---|---|---|
| 1 | Symbol names globally unique and greppable | yes |
| 2 | One responsibility per file, bounded size | yes |
| 3 | Dependencies flow one way, no cycles | yes |
| 4 | Contracts separate from implementations (types/interfaces in their own files) | no |
| 5 | Paths carry meaning (the directory predicts the contents) | no |
| 6 | One discoverable entry point per module | no |

### Part B — acceptance pass at wrap-up (the core action)

Run as the task wraps up, before delivery.

**1. Determine scope**

Take the files touched in this task via `git diff --name-only` (plus untracked
new files), and keep only:

- newly added files
- substantially rewritten files — defined as: lines changed by this diff in that
  file ≥ 50% of the file's current total line count

Skip existing files that were only lightly modified. Old code enters scope only
when this task happens to be rewriting it.

**2. Rule 1 — naming**

- Extract the public symbols added in this task
- Match against the generic-name blacklist: `handle` `process` `manager`
  `helper` `util` `data` `info` `common` `base`
- Whole-word grep each added symbol; fail on either of:
  - another **definition** of the same name exists in the repository (a
    collision — grep cannot tell them apart)
  - more than 30 whole-word hits (the name is so generic that locating it is
    itself a search)

**3. Rule 2 — granularity**

- Count lines for the in-scope files; default limit 250
- For files over the limit, try to summarize the responsibility in one sentence;
  if you can't, it does more than one thing — split it

**4. Rule 3 — dependencies**

Check the imports / uses added in this task:

- do they create a cycle
- do they bypass a public entry point and reference another module's internal
  path directly

**5. Verdict**

Report each rule as "pass / fail + exact location". A fail means go back and fix
it, then re-run steps 2–4.

## Three details that must be handled

**False-positive exclusions.** None of the following take part in the naming
check; skip this and the first run produces false positives and the user turns it
off on the spot:

- names mandated by a language or framework: `main`, `new`, `Default`,
  `index.ts`, `mod.rs`, `__init__.py`, etc.
- test files
- generated code

**Threshold override.** The default line limit is 250. A project may override it
with one line in its own `CLAUDE.md`:

```
greppable: max-file-lines = 400
```

The skill uses the project's value when it finds that line. No extra
configuration file is introduced.

**Waiver mechanism.** A rule may be waived and the work continued, provided the
reason is given — but it must be **stated explicitly**, never skipped silently.
An acceptance mechanism with no waiver escape hatch gets bypassed wholesale at
the first legitimate exception.

## Explicitly out of scope

- Whole-repository audit mode — revisit once this version runs smoothly
- Index file generation / maintenance — introduces a drift burden and couples to
  specific projects
- Dead-code detection, comment coverage — that's a linter's job
- File-header documentation templates — precisely the hand-written metadata this
  design judges harmful

## Success criteria

- Zero false positives on the first run in an unfamiliar project
- The acceptance pass usually passes first time (because Part A is already built
  into the writing process); the checklist mainly acts as a backstop
- The whole pass runs over a single diff, needing only a handful of greps and one
  line count

## Validation record (2026-08-29)

**Fixture verdict**: exactly matched the expectation table — the 3 violations
each landed on the right rule, and the 4 control files (test file, `mod.ts`, an
untouched historical file with a generic name, a normal re-export) produced zero
false positives.

**Real repository**: the current changeset of `unitysource2022`, 1715 files,
1061 source files after exclusions. Rules 1a and 3a ended with **zero false
positives**.

**Corrections made to eliminate false positives** (all driven by actually
running the checks, none anticipated):

| # | Symptom | Root cause | Fix |
|---|---|---|---|
| 1 | Every Rust type with an impl block reported as a collision | `impl` treated as a definition keyword | remove `impl` from `$DEF` |
| 2 | Command hit the 2-minute timeout | `grep -r` scanning the whole engine tree | switch to `git grep`, 2min → 0.4s |
| 3 | New files not scanned at all | `git grep` searches only tracked files by default | add `--untracked` |
| 4 | Documentation code snippets counted as definitions | non-source files not excluded | add `$NONSRC` path exclusions |
| 5 | `Manager` missed | blacklist match was case-sensitive | add `-i` to the blacklist match |
| 6 | **35 false positives**: local variables like `var process = ...` | `var`/`let`/`const` present in `$DEF` | remove all three from `$DEF` |
| 7 | `struct data` inside a comment matched | comment lines not filtered | add the `$NOCOMMENT` filter |
| 8 | `IntegrationTests/` not excluded | test paths matched by equality | match directory names by **containment** |

The cost of fix 6 is that symbols defined with a top-level `const` are no longer
checked (under-reporting). That is a deliberate trade: prefer under-reporting to
over-reporting.

**Noise level of rule 2**: 137 of the 1034 files in that changeset exceed 250
lines (13%). That changeset is a whole build-system migration, so its scale is
atypical; extrapolating at 13%, a normal 10-file task yields about 1 file needing
human judgement, which is acceptable.
