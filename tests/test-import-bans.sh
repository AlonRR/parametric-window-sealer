#!/usr/bin/env bash
# Positive and negative controls for the import bans in .oxlintrc.jsonc (eslint/no-restricted-imports):
# the workspace's packages depend one way. The command (packages/cli), the MCP server
# (packages/mcp) and the page (web) import the library (packages/core) by its name and its
# public entry only, `parametric-window-sealer`; nothing imports one of those three, the library
# least of all; and no relative path climbs from one package into another.
#
# Each case writes one small file at a real path in a copy of the workspace's layout, lints it
# with the repository's own .oxlintrc.jsonc (copied unchanged), and reads the verdict:
#   refuse  oxlint exits 1 EXACTLY and names eslint(no-restricted-imports)
#   allow   oxlint exits 0: the file is clean under every rule, the ban included
# A probe file is otherwise clean (each import is re-exported, so nothing is unused), so a
# refusal comes from the ban; the positive control at the top shows a probe really is linted.
#
# Run from anywhere, after `npm ci` at the repo root:  bash tests/test-import-bans.sh
set -uo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
OXLINT="$ROOT/node_modules/.bin/oxlint"
if [ ! -x "$OXLINT" ]; then
  echo "oxlint not found at $OXLINT: run npm ci at the repo root" >&2
  exit 2
fi

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
cp "$ROOT/.oxlintrc.jsonc" "$WORK/.oxlintrc.jsonc"

ran=0
failed=0
n=0

# probe <refuse|allow|rule:NAME> <path in the workspace> <label> <line>...
probe() {
  local want=$1 rel=$2 label=$3 code ok=0 dir file
  shift 3
  n=$((n + 1))
  dir="$WORK/$(dirname "$rel")"
  file="$dir/probe$n.$(basename "$rel")"
  mkdir -p "$dir"
  printf '%s\n' "$@" > "$file"
  "$OXLINT" -c "$WORK/.oxlintrc.jsonc" "$file" > "$WORK/out.txt" 2>&1
  code=$?
  ran=$((ran + 1))
  case $want in
    refuse) [ "$code" -eq 1 ] && grep -q 'eslint(no-restricted-imports)' "$WORK/out.txt" && ok=1 ;;
    allow) [ "$code" -eq 0 ] && ok=1 ;;
    rule:*) [ "$code" -eq 1 ] && grep -q "(${want#rule:})" "$WORK/out.txt" && ok=1 ;;
  esac
  if [ "$ok" -eq 1 ]; then
    printf 'ok    %-14s %s\n' "$want" "$label"
  else
    printf 'FAIL  %-14s %s (exit %s)\n' "$want" "$label" "$code"
    sed 's/^/        /' "$WORK/out.txt" | head -6
    failed=$((failed + 1))
  fi
  rm -f "$file"
}

# The control: a probe is linted with this config (a var is refused by eslint/no-var).
probe rule:no-var packages/core/src/x.ts "control: a probe file is linted with the repo's config" \
  'var x = 1;' 'export { x };'

# Nothing imports the command, the MCP server or the page, by name or by a path inside it.
probe refuse packages/core/src/x.ts "the library imports the command by name" \
  'import { a } from "parametric-window-sealer-cli";' 'export { a };'
probe refuse packages/core/src/x.ts "the library imports the MCP server by name" \
  'import { a } from "parametric-window-sealer-mcp";' 'export { a };'
probe refuse packages/core/src/x.ts "the library imports the page by name" \
  'import { a } from "parametric-window-sealer-web";' 'export { a };'
probe refuse packages/core/test/x.test.ts "a library test imports a file inside the page's package" \
  'import { a } from "parametric-window-sealer-web/src/main.js";' 'export { a };'
probe refuse packages/core/src/x.ts "the library imports a type from the page" \
  'import type { A } from "parametric-window-sealer-web";' 'export type { A };'
probe refuse packages/cli/src/x.ts "the command imports the MCP server" \
  'import { a } from "parametric-window-sealer-mcp";' 'export { a };'
probe refuse packages/mcp/src/x.ts "the MCP server imports the command" \
  'import { a } from "parametric-window-sealer-cli";' 'export { a };'
probe refuse web/src/x.ts "the page imports the command" \
  'import { a } from "parametric-window-sealer-cli";' 'export { a };'
probe refuse web/src/x.ts "the page re-exports from the MCP server" \
  'export { a } from "parametric-window-sealer-mcp";'
probe refuse packages/core/src/x.ts "the library loads the command with a dynamic import" \
  'export const m = await import("parametric-window-sealer-cli");'
probe refuse packages/cli/scripts/x.mjs "a plain-JavaScript script of the command imports the MCP server" \
  'import { a } from "parametric-window-sealer-mcp";' 'export { a };'

# The library is reached by its public entry only, never a file inside it.
probe refuse web/src/x.ts "the page imports a source file of the library by name" \
  'import { a } from "parametric-window-sealer/src/joint.js";' 'export { a };'
probe refuse packages/cli/src/x.ts "the command imports the library's build output by path" \
  'import { a } from "parametric-window-sealer/dist/index.js";' 'export { a };'

# No relative path leaves its package.
probe refuse packages/core/src/x.ts "the library reaches the command by a relative path" \
  'import { a } from "../../cli/src/run.js";' 'export { a };'
probe refuse packages/core/test/sub/x.test.ts "a library test reaches the page by a relative path" \
  'import { a } from "../../../../web/src/main.js";' 'export { a };'
probe refuse web/src/x.ts "the page reaches the library's source by a relative path" \
  'import { a } from "../../packages/core/src/index.js";' 'export { a };'
probe refuse packages/mcp/src/x.ts "the MCP server reaches the library's source by a relative path" \
  'import { a } from "../../core/src/index.js";' 'export { a };'

# What the packages do today stays allowed.
probe allow packages/cli/src/x.ts "the command imports the library by name" \
  'import { a } from "parametric-window-sealer";' 'export { a };'
probe allow web/src/x.ts "the page imports the library by name, and three" \
  'import { a } from "parametric-window-sealer";' 'import { b } from "three";' 'export { a, b };'
probe allow packages/mcp/src/x.ts "the MCP server imports its SDK by a subpath" \
  'import { a } from "@modelcontextprotocol/sdk/server/mcp.js";' 'export { a };'
probe allow packages/core/src/x.ts "the library imports its own files" \
  'import { a } from "./joint.js";' 'export { a };'
probe allow packages/core/test/x.test.ts "a library test imports the library's source" \
  'import { a } from "../src/index.js";' 'export { a };'
probe allow packages/core/test/sub/x.test.ts "a test two folders down imports its package's source" \
  'import { a } from "../../src/index.js";' 'export { a };'
probe allow packages/core/src/x.ts "a package whose name only starts like the command's" \
  'import { a } from "parametric-window-sealer-clinic";' 'export { a };'
probe allow packages/core/scripts/x.mjs "the library's dist check loads the library by name" \
  "const api = await import('parametric-window-sealer');" 'export { api };'

echo
echo "$ran cases run, $((ran - failed)) passed, $failed failed"
[ "$failed" -eq 0 ]
