# Skills

Agent skills focused on one idea: **make code cheap for agents to find, at write
time.**

Tools like code-graph indexers are *read-time compensation*: the code can be
written any way at all, and a separate index is built afterwards to cope with it.
These skills invert that — they constrain how code is written so that `grep` and
`glob` are already a good enough index.

The design rule throughout: **only conventions that a machine can check make it
into an acceptance rule.** No hand-written "what / deps / used-by" file headers —
that metadata drifts, and a stale index is worse than no index, because the agent
believes it and then goes the wrong way.

## Skills in this repo

### `writing-greppable-code`

An agent's primary index is grep. Code that is friendly to grep is cheap for an
agent to work with.

What actually burns tokens is never "there's no dependency graph". It is three
things: **locating** (not knowing which file to read, and grep returning noise),
**scaffolding** (being forced to pull in a lot of unrelated context to understand
one function), and **chasing chains** (following calls across files, where every
hop is another full Read).

The skill has two parts:

- **Part A, write-time guidance** — six rules to read before you start (unique
  greppable names, file granularity, dependency direction, contracts separate
  from implementations, paths carry meaning, one entry point per module)
- **Part B, acceptance pass before delivery** — three mechanical checks over the
  current diff, reporting each as "pass / fail + exact location"

**New code only; it is not a health check on the existing tree.** Reporting
hundreds of historical issues on the first run in an existing repository means
the user's first reaction is to turn it off. Old code enters scope only when the
task happens to be rewriting it.

Zero dependencies: only `git` / `grep` / `wc`. Not tied to a language, nothing to
install.

## How this differs from a style guide

Every acceptance rule here was **run against real repositories and corrected**,
rather than reasoned out on paper.

Development used a controlled fixture (3 planted violations plus 4
false-positive controls) alongside a real 1715-file changeset. Half the commands
written in the plan turned out to be wrong, and every one of those was exposed by
running them:

| Symptom | Fix |
|---|---|
| Every Rust type with an `impl` block reported as a collision | remove `impl` from the definition-keyword list |
| Command hit the 2-minute timeout | `grep -r` → `git grep`, 2min → 0.4s |
| New files not scanned at all | add `--untracked` |
| Documentation code snippets counted as definitions | exclude non-source paths |
| `Manager` missed | add `-i` to the blacklist match |
| **35 false positives**: local variables like `var process = ...` | remove `var`/`let`/`const` from the definition-keyword list |
| `struct data` inside a comment matched | add a comment-line filter |
| `IntegrationTests/` not excluded | match directory names by containment |

Final state: the fixture's 3 violations detected exactly, and **zero false
positives** across 1061 source files in the real repository.

Full design trade-offs and the validation record are in
[DESIGN.md](skills/engineering/writing-greppable-code/DESIGN.md); the fixture
generator is
[fixtures/setup-fixture.sh](skills/engineering/writing-greppable-code/fixtures/setup-fixture.sh)
— run it yourself to reproduce the results.

## Known limitations

Stated here as well as inside the skill, not hidden:

1. **Symbols defined with a top-level `const` are not checked.** This is the
   price of eliminating those 35 false positives — a deliberate choice to
   under-report rather than over-report.
2. **Only direct two-way cycles are detected**, not multi-hop cycles. Full
   cross-language cycle detection needs real dependency resolution, which is
   outside the "zero dependencies, plain portable commands" boundary.
3. **The file-granularity rule is noisy.** In a changeset that migrated an entire
   build system, 13% of files exceeded 250 lines. On a normal-sized task that is
   roughly 1 file per 10 needing human judgement; a large migration will leave
   hundreds to judge.

## Configuration

The file line limit defaults to 250. A project can override it with one line in
its own `CLAUDE.md`:

```
greppable: max-file-lines = 400
```

No extra configuration file is introduced.

## Install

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

## Acknowledgement

Repository structure modelled on
[mattpocock/skills](https://github.com/mattpocock/skills).

## License

MIT
