#!/usr/bin/env bash
# 生成 writing-greppable-code 的验收夹具仓库。
# 只造文件，不做任何判定。
set -euo pipefail

FIXTURE="${1:-/tmp/greppable-fixture}"
rm -rf "$FIXTURE"
mkdir -p "$FIXTURE/src/core/internal" "$FIXTURE/src/app" "$FIXTURE/tests"
cd "$FIXTURE"
git init -q
git config user.email fixture@example.com
git config user.name fixture

# --- 基线：已提交的历史代码，含一处历史违规，验收必须放过它 ---
cat > src/legacy_data.ts <<'EOF'
// 历史文件：名字很泛，但本次未改动，验收必须跳过
export function data(x: number) { return x; }
EOF
cat > src/index.ts <<'EOF'
export { resolveToolchainRoot } from "./app/resolve_toolchain_root";
EOF
git add -A && git commit -q -m "baseline"

# --- 以下为"本次改动"，未提交，构成验收范围 ---

# 违规 A（规则1）：泛名黑名单命中 + 与历史文件同名定义撞车
cat > src/app/data_manager.ts <<'EOF'
export function data(input: string) { return input; }
export class Manager {}
EOF

# 合规：名字唯一且可 grep
cat > src/app/resolve_toolchain_root.ts <<'EOF'
export function resolveToolchainRoot(sdk: string): string { return sdk; }
EOF

# 违规 B（规则2）：超出默认 250 行上限
{ echo "export const rows = ["; for i in $(seq 1 300); do echo "  $i,"; done; echo "];"; } > src/app/huge_table.ts

# 违规 C（规则3）：从模块外部直插 internal 路径
cat > src/app/reach_inside.ts <<'EOF'
import { secretToken } from "../core/internal/secret_token";
export const leaked = secretToken;
EOF
cat > src/core/internal/secret_token.ts <<'EOF'
export const secretToken = "s";
EOF

# 假阳性素材：测试文件与语言强制名，验收必须一条都不报
cat > tests/resolve_toolchain_root.test.ts <<'EOF'
export function data() { return 1; }
export class Manager {}
EOF
cat > src/app/mod.ts <<'EOF'
export const main = 1;
EOF

echo "fixture ready: $FIXTURE"
