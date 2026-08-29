#!/usr/bin/env bash
# Builds the acceptance fixture repository for writing-greppable-code.
# It only creates files; it makes no judgements.
set -euo pipefail

FIXTURE="${1:-/tmp/greppable-fixture}"
rm -rf "$FIXTURE"
mkdir -p "$FIXTURE/src/core/internal" "$FIXTURE/src/app" "$FIXTURE/tests"
cd "$FIXTURE"
git init -q
git config user.email fixture@example.com
git config user.name fixture

# --- Baseline: committed history, including one historical violation the
# --- acceptance pass must let through.
cat > src/legacy_data.ts <<'EOF'
// Historical file: very generic name, but untouched in this task,
// so the acceptance pass must skip it.
export function data(x: number) { return x; }
EOF
cat > src/index.ts <<'EOF'
export { resolveToolchainRoot } from "./app/resolve_toolchain_root";
EOF
git add -A && git commit -q -m "baseline"

# --- Everything below is "this task's changes": uncommitted, and therefore
# --- the acceptance scope.

# Violation A (rule 1): hits the generic-name blacklist, and collides with a
# same-named definition in the historical file.
cat > src/app/data_manager.ts <<'EOF'
export function data(input: string) { return input; }
export class Manager {}
EOF

# Compliant: unique, greppable name.
cat > src/app/resolve_toolchain_root.ts <<'EOF'
export function resolveToolchainRoot(sdk: string): string { return sdk; }
EOF

# Violation B (rule 2): over the default 250-line limit.
{ echo "export const rows = ["; for i in $(seq 1 300); do echo "  $i,"; done; echo "];"; } > src/app/huge_table.ts

# Violation C (rule 3): reaches into an internal path from outside the module.
cat > src/app/reach_inside.ts <<'EOF'
import { secretToken } from "../core/internal/secret_token";
export const leaked = secretToken;
EOF
cat > src/core/internal/secret_token.ts <<'EOF'
export const secretToken = "s";
EOF

# False-positive controls: a test file and a language-mandated name.
# The acceptance pass must report neither.
cat > tests/resolve_toolchain_root.test.ts <<'EOF'
export function data() { return 1; }
export class Manager {}
EOF
cat > src/app/mod.ts <<'EOF'
export const main = 1;
EOF

echo "fixture ready: $FIXTURE"
