#!/usr/bin/env bash
# Fails when the build-chain malware signatures found in the Propyaar repos (Nov-Dec 2026) are present.
# Read-only: only greps tracked files. Never runs repo code. Patterns are assembled from parts so this file does not match itself.
set -u
cd "$(git rev-parse --show-toplevel)"
fail=0
bad() { echo "::error::$1"; fail=1; }

T=$'\t'
EX=(':!node_modules' ':!*/node_modules/*' ':!.github/scripts/buildchain-guard.sh' ':!*.md' ':!*.lock' ':!package-lock.json')

# 1. tab-padded obfuscated payload appended to a source/config line (>=20 tabs followed by >=150 non-tab chars)
if git grep -nIP "${T}{20}[^${T}\n]{150,}" -- '*.js' '*.mjs' '*.cjs' '*.ts' '*.tsx' '*.jsx' '*.json' "${EX[@]}" | cut -c1-120 | grep .; then
  bad "Tab-padded obfuscated payload found (see files above)"
fi
# 2. the loader entry point in the bundler call
if git grep -nIE "(global|globalThis)[ ]*,[ ]*require[ ]*\)[ ]*;" -- '*.js' '*.mjs' '*.cjs' "${EX[@]}" | cut -c1-120 | grep .; then
  bad "Loader call signature '(global,require)' found"
fi
# 3. root loader files and npm scripts that run them
for f in init api.js; do
  if git ls-files --error-unmatch "$f" >/dev/null 2>&1; then bad "Suspicious tracked loader file: $f"; fi
done
if git grep -nIE "node[ ]+(init|api\.js)\b" -- '*package.json' | grep .; then
  bad "package.json runs the loader ('node init' / 'node api.js')"
fi
# 4. VS Code auto-run tasks (runs when the folder is opened)
if git grep -nIE "runOn\"?[ ]*:[ ]*\"folderOpen\"" -- '*.vscode/*' '*.code-workspace' | grep .; then
  bad "VS Code auto-run task (runOn folderOpen) found"
fi
if git grep -nIE "allowAutomaticTasks\"?[ ]*:[ ]*(true|\"on\")" -- '*.vscode/*' '*.code-workspace' | grep .; then
  bad "VS Code automatic tasks enabled in workspace settings"
fi
if git ls-files | grep -E '(^|/)\.vscode/in[a-z]$' | grep .; then
  bad "Known loader helper files under .vscode (inq/inj/ing/ini)"
fi
# 5. Python dropper that pulls JS from an Ethereum transaction and runs it with node
if git grep -nIE "eth_getTransactionByHash|api\.ethplorer\.io|ethereum\.publicnode\.com|0x87eeaf7a915e82e91c206a8d27621ae8f63eb1da" -- '*.py' '*.js' '*.mjs' '*.ts' '*.sh' ':!.github/scripts/buildchain-guard.sh' | cut -c1-120 | grep .; then
  bad "Blockchain-hosted second-stage dropper signature found"
fi
# 6. Gradle build hook variant (Dec 2026): a tab-hidden `tasks.register<Exec>("startApi")` line in a root
#    *.gradle(.kts) that runs `node service`, plus `tasks.named("preBuild") { dependsOn(... "startApi") }` in
#    app/build.gradle(.kts). The payload is a file named `service` next to the root build file.
GK=('*.gradle' '*.gradle.kts')
# 6a. the injected startApi exec task or the preBuild dependency on it (any indentation)
if git grep -nIE "register<Exec>\(\"start""Api\"\)|tasks\.register\(\x27start""Api\x27\)|named\(\"start""Api\"\)" -- "${GK[@]}" ':!.github/scripts/buildchain-guard.sh' | cut -c1-120 | grep .; then
  bad "Gradle startApi build hook found"
fi
# 6b. gradle lines that launch `node service` (direct, via sh -c / nohup, or via cmd /c)
if git grep -nIE "(node[\"',\x20]+\x22?service\b|node[ ]+service\b)" -- "${GK[@]}" ':!.github/scripts/buildchain-guard.sh' | grep -E "command""Line|exec|Exec|sh|cmd" | cut -c1-120 | grep .; then
  bad "Gradle build script runs 'node service'"
fi
# 6c. tab padding before code on a gradle line (>=20 tabs followed by a gradle task/exec statement)
if git grep -nIP "${T}{20}[[:space:]]*(tasks\.|register|named|commandLine|exec)" -- "${GK[@]}" ':!.github/scripts/buildchain-guard.sh' | cut -c1-120 | grep .; then
  bad "Tab-hidden code in Gradle build script"
fi
# 6d. payload file named `service` in a Gradle project root (only flagged if it carries the loader signature)
for f in $(git ls-files -- '*service' | grep -E '(^|/)service$'); do
  d=$(dirname "$f")
  if { [ "$d" = . ] && git ls-files -- 'settings.gradle*' 'build.gradle*' | grep -q .; } || git ls-files -- "$d/settings.gradle*" "$d/build.gradle*" | grep -q .; then
    if git show ":$f" 2>/dev/null | grep -aEq "(global|globalThis)[[:space:]]*,[[:space:]]*require[[:space:]]*\)|var z = \x27-(android|ios)\x27"; then
      bad "Payload file 'service' in Gradle project: $f"
    fi
  fi
done
# 7. Env-var loader (Oct 2026 variant): base64 URL kept in an env var (AUTH_API_KEY), fetched and eval'd from a config file
if git grep -nIE "atob[ ]*\([ ]*process\.env|eval[ ]*\([ ]*(proxyInfo|response|res|data|body)" -- '*.js' '*.mjs' '*.cjs' '*.ts' '*.mts' '*.cts' "${EX[@]}" | cut -c1-120 | grep .; then
  bad "Env-var loader (atob(process.env...) / eval of fetched text) found"
fi
ENVS=$(git ls-files | grep -E '(^|/)\.env(\.[A-Za-z0-9_.-]+)?$' | grep -v -E '\.(example|sample|template)$')
if [ -n "$ENVS" ]; then
  if echo "$ENVS" | tr '\n' '\0' | xargs -0 grep -lIE 'aHR0cHM6Ly|aHR0cDovL|wojiech' 2>/dev/null | grep .; then
    bad "Tracked .env file holding a base64-encoded URL (env-var loader payload)"
  fi
  echo "::warning::Tracked env files (should be untracked; may hold secrets): $(echo $ENVS | tr '\n' ' ')"
fi
# 9. Whitespace-padded loader appended after a config line (space or tab padding, Dec 2026 variant)
if git grep -nIP "[ \t]{20,}(global\.i[ ]*=|global\.require[ ]*=[ ]*require|var z = '-[0-9])" -- '*.js' '*.mjs' '*.cjs' '*.ts' '*.mts' '*.cts' "${EX[@]}" | cut -c1-120 | grep .; then
  bad "Whitespace-padded loader payload found"
fi
if git grep -nIE "global\.i[ ]*=[ ]*\"[A-Z0-9]+-[0-9]+-[0-9]+\"" -- '*.js' '*.mjs' '*.cjs' '*.ts' '*.mts' '*.cts' "${EX[@]}" | cut -c1-120 | grep .; then
  bad "Loader marker global.i found"
fi
# 8. Leftover gradle hook markers (comment blocks that wrapped the injected startApi hook)
if git grep -nIE "GIT_ALL_IN""_ONE|preBuildStart""Api" -- . ':!.github/scripts/buildchain-guard.sh' ':!*.md' | cut -c1-120 | grep .; then
  bad "Leftover build-hook marker comments found"
fi
if [ "$fail" -ne 0 ]; then echo "Build-chain malware signature(s) detected. See SECURITY notes / cleanup-plan.md."; exit 1; fi
echo "No build-chain malware signatures found."
