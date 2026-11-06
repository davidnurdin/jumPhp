#!/usr/bin/env bash
# The IDE's windows, played for real on a virtual screen (the page's window.jumphpIde, like ui-claude-check.sh):
#   - every tool window opens without a JavaScript error or an unhandled rejection
#   - a revoked GitHub token (jumphp.net says "Bad credentials") shows a "Sign in again" button, not a bare error
# Run from the repository root:  games/ide/tools/ui-ide-check.sh      (exit 0 = all good)
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
cd "$ROOT"
W="$(mktemp -d)"; trap 'rm -rf "$W"' EXIT
mkdir -p "$W/project"
cp -r games/hello-world/. "$W/project/" 2>/dev/null || true
git -C "$W/project" init -q 2>/dev/null && echo hello > "$W/project/brand-new-file.txt"
JS="const w = (ms) => new Promise(r => setTimeout(r, ms));
window.__errs = []; window.addEventListener('error', (e) => window.__errs.push(String(e.message)));
window.addEventListener('unhandledrejection', (e) => window.__errs.push('rejection: ' + String(e.reason && e.reason.message || e.reason)));
(async () => { await w(4000); const a = window.jumphpIde; const opened = []; const failed = [];
  for (const id of Object.keys(a.tools)) { const before = window.__errs.length; try { a.showTool(id, true); await w(700); } catch (e) { window.__errs.push(id + ': ' + e.message); }
    (window.__errs.length === before ? opened : failed).push(id); }
  a.showTool('commit', true); await w(2500);
  const gitShows = document.body.innerText.includes('brand-new-file.txt');
  a.githubError(new Error('Your jumphp.net session has ended: sign in again.'), 'Publish', () => null); await w(600);
  const e2 = new Error('Server says no.'); e2.actions = [{ action: 'open', label: 'Open the page', url: 'https://jumphp.net/' }, { action: 'retry', label: 'Try again now' }];
  a.githubError(e2, 'Publish', () => null); await w(600);
  jumphp.send('log', { gitShows, buttons: document.body.innerText.includes('Open the page') && document.body.innerText.includes('Try again now'), tools: opened, failed, errors: window.__errs.slice(0, 5), signIn: document.body.innerText.includes('Sign in again') }); })();"
out="$(docker run --rm --user "$(id -u):$(id -g)" -v "$PWD:/workspace" -v "$W/project:/project" -w /workspace/games/ide -e HOME=/tmp -e XDG_RUNTIME_DIR=/tmp \
  -e JUMPHP_TAURI_LIB=/workspace/build/tauri/linux-x86_64/libjumphp_tauri.so -e JUMPHP_IDE_PROJECT=/project -e JUMPHP_SCREENSHOT=/tmp/ui.png -e JUMPHP_MAX_FRAMES=1500 \
  -e JUMPHP_VAR=/tmp/ide-var -e "JUMPHP_IDE_EVAL=$JS" jumphp/tauri:dev jumphp-xvfb php app.php 2>&1 | grep '^\[page\]' || true)"
python3 - "$out" <<'PY'
import json, sys
line = next((l for l in sys.argv[1].splitlines() if 'signIn' in l), '')
d = json.loads(line[len('[page] '):]) if line else {}
ok = lambda name, cond: print(('  ok   ' if cond else '  FAIL ') + name) or cond
r = [ok('the page answered', bool(d)),
     ok(f"{len(d.get('tools', []))} tool windows open without an error" + (f" (failed: {d.get('failed')}, {d.get('errors')})" if d.get('failed') else ''), bool(d) and not d.get('failed') and len(d.get('tools', [])) > 5),
     ok('the buttons the server attaches to an error (actions) are in the notification', d.get('buttons') is True),
     ok('the Commit window lists a file changed in the project (git)', d.get('gitShows') is True),
     ok('a revoked GitHub token offers "Sign in again"', d.get('signIn') is True)]
print('all good' if all(r) else 'some checks FAILED'); sys.exit(0 if all(r) else 1)
PY
