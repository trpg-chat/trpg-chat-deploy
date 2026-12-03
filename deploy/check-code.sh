#!/usr/bin/env bash
set -euo pipefail

cd "$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"

shell_files=()
while IFS= read -r -d '' file; do
  shell_files+=("$file")
  bash -n "$file"
done < <(git ls-files -z -- '*.sh')
shfmt -d -i 2 -ci -bn -sr "${shell_files[@]}"

prettier_files=(.prettierrc.json)
while IFS= read -r -d '' file; do
  if [[ ! -L "$file" ]]; then
    prettier_files+=("$file")
  fi
done < <(git ls-files -z -- '*.yaml' '*.yml' '*.mjs' 'deploy/portal/*.css' 'deploy/portal/*.html')
npx --yes prettier@3.6.2 --check "${prettier_files[@]}"

while IFS= read -r -d '' file; do
  node --check "$file"
done < <(git ls-files -z -- '*.mjs')
git ls-files -z -- '*.py' | xargs -0 python3 -c '
import sys
from pathlib import Path

for file in sys.argv[1:]:
    compile(Path(file).read_bytes(), file, "exec")
'
