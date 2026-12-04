#!/usr/bin/env bash
# PostToolUse hook (Edit|Write): formats the edited Terraform file under monitoring/ with
# terraform fmt. Silent when the file is formatted or out of scope; otherwise sends the error,
# such as a syntax error, to Claude (exit 2). Validation and tests stay in check-monitoring.sh,
# since they need the whole configuration initialised.
set -uo pipefail

cd "$CLAUDE_PROJECT_DIR"

# Hooks inherit the PATH of the process that launched claude; without node or terraform every edit would pass unformatted.
for tool in node terraform; do
  if ! command -v "$tool" >/dev/null; then
    echo "$tool not on PATH; launch claude from a shell that has it" >&2
    exit 1
  fi
done

# The hook input is JSON on stdin; node is pinned in .nvmrc, so no extra tool is needed to parse it.
file=$(node -e 'let d="";process.stdin.on("data",c=>d+=c).on("end",()=>process.stdout.write(JSON.parse(d).tool_input?.file_path??""))')
[[ "$file" == "$CLAUDE_PROJECT_DIR"/monitoring/* && -f "$file" ]] || exit 0
[[ "$file" == *.tf || "$file" == *.tfvars || "$file" == *.tftest.hcl ]] || exit 0

out=$(terraform fmt "$file" 2>&1) && exit 0
echo "$out" >&2
exit 2
