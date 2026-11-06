#!/usr/bin/env bash
# The IDE's Claude window, checked for real (the IDE on a virtual screen, a stand-in `claude` that logs what it is sent):
#   - the mode selector: a change restarts claude with --resume of the same session (the conversation's context is kept)
#   - at 85 % of the context, /compact is sent by itself
#   - IA/HISTORY: a turn's conversation and its commands with their results, numbered, in a file of their own
#   - the window does not jump back to the top (after being put back in the page / after a permission dialog), and a reader who scrolled up
#     is left where they were
#   - the permission dialog offers a duration and a scope
# Run from the repository root:  games/ide/tools/ui-claude-check.sh      (exit 0 = all good)
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
cd "$ROOT"
W="$(mktemp -d)"; trap 'rm -rf "$W"' EXIT
mkdir -p "$W/fake" "$W/log" "$W/project"
cp -r games/hello-world/. "$W/project/" 2>/dev/null || true
cat > "$W/fake/claude" <<'FAKE'
#!/bin/sh
[ "$1" = --version ] && { echo '9.9 (Claude Code)'; exit 0; }
echo "ARGS $*" >> /fake-log/claude.log
while read -r line; do
  echo "MSG $line" >> /fake-log/claude.log
  printf '%s\n' '{"type":"system","subtype":"init","session_id":"sess-test0001","model":"claude-opus-5-5"}'
  printf '%s\n' '{"type":"assistant","session_id":"sess-test0001","message":{"content":[{"type":"text","text":"Running the tests."},{"type":"tool_use","id":"tu1","name":"Bash","input":{"command":"bin/jumphp test hero"}}],"usage":{"input_tokens":170000,"output_tokens":100}}}'
  printf '%s\n' '{"type":"user","session_id":"sess-test0001","message":{"content":[{"type":"tool_result","tool_use_id":"tu1","content":"FAIL boom"}]}}'
  printf '%s\n' '{"type":"result","subtype":"success","session_id":"sess-test0001","duration_ms":900,"modelUsage":{"m":{"contextWindow":200000}}}'
done
FAKE
chmod +x "$W/fake/claude"
fail=0
run() {   # run <frames> <js>: the page's log lines
  docker run --rm --user "$(id -u):$(id -g)" -v "$PWD:/workspace" -v "$W/project:/project" -v "$W/fake/claude:/usr/local/bin/claude:ro" -v "$W/log:/fake-log" \
    -w /workspace/games/ide -e HOME=/tmp -e XDG_RUNTIME_DIR=/tmp -e JUMPHP_TAURI_LIB=/workspace/build/tauri/linux-x86_64/libjumphp_tauri.so \
    -e JUMPHP_IDE_PROJECT=/project -e "JUMPHP_SCREENSHOT=/tmp/ui.png" -e "JUMPHP_MAX_FRAMES=$1" -e JUMPHP_VAR=/tmp/ide-var \
    -e "JUMPHP_IDE_EVAL=window.addEventListener('unhandledrejection', (e) => jumphp.send('log', {rejection: String(e.reason && e.reason.message || e.reason)})); $2" \
    jumphp/tauri:dev jumphp-xvfb php app.php 2>&1 | grep '^\[page\]' || true
}
check() { if [ "$2" = ok ]; then echo "  ok   $1"; else echo "  FAIL $1"; fail=1; fi; }
JS_PRE="const w = (ms) => new Promise(r => setTimeout(r, ms)); await w(4000); const a = window.jumphpIde; a.showTool('claude', true); await w(800); const p = a.claude; const c = p.current() || p.convs[0];"

echo "mode change + /compact + history"
out="$(run 1200 "(async () => { $JS_PRE p.setMode('plan'); c.input.value = 'hello'; await c.send(); await w(3500); p.setMode('auto'); c.input.value = 'again'; await c.send(); await w(3000); jumphp.send('log', {done: true, select: p.modeSelect.value}); })();")"
grep -q -- '--permission-mode plan' "$W/log/claude.log" && check "first turn runs in plan mode" ok || check "first turn runs in plan mode" no
grep -q -- '--permission-mode auto --resume sess-test0001' "$W/log/claude.log" && check "another mode resumes the same session" ok || check "another mode resumes the same session" no
grep -q '"text":"/compact"' "$W/log/claude.log" && check "/compact sent at 85 % of the context" ok || check "/compact sent at 85 % of the context" no
ls "$W"/project/IA/HISTORY/INDEX.md >/dev/null 2>&1 && check "IA/HISTORY/INDEX.md written" ok || check "IA/HISTORY/INDEX.md written" no
grep -q 'bin/jumphp test hero' "$W"/project/IA/HISTORY/CLAUDE/*/*/*.actions.md 2>/dev/null && grep -q 'FAIL boom' "$W"/project/IA/HISTORY/CLAUDE/*/*/*.actions.md && check "the command and its result are in the .actions.md file" ok || check "the command and its result are in the .actions.md file" no
grep -q '/IA/' "$W/project/.gitignore" && check "IA/ is in .gitignore" ok || check "IA/ is in .gitignore" no

echo "scrolling"
out="$(run 1500 "(async () => { $JS_PRE for (let i = 0; i < 40; i++) c.add({ role: 'assistant', text: 'Message ' + i }); await w(800); const l = c.log; const max = () => l.scrollHeight - l.clientHeight; const parent = c.node.parentNode; c.node.remove(); await w(100); parent.append(c.node); await w(1200); const atEnd = { top: Math.round(l.scrollTop), max: max() }; l.dispatchEvent(new Event('wheel')); l.scrollTop = 600; await w(900); p.tools.tool_permission({tool_name: 'Bash', input: {command: 'ls'}}); await w(1500); jumphp.send('log', { atEnd, afterDialog: Math.round(l.scrollTop), hasSelect: !!document.querySelector('.dialog select, .modal select') }); })();")"
python3 - "$out" <<'PY' || fail=1
import json, re, sys
line = next((l for l in sys.argv[1].splitlines() if 'atEnd' in l), '')
d = json.loads(line[len('[page] '):]) if line else {}
ok = lambda name, cond: print(('  ok   ' if cond else '  FAIL ') + name) or cond
r = [ok('put back in the page at the end: it stays at the end', d.get('atEnd', {}).get('top') == d.get('atEnd', {}).get('max') and d.get('atEnd', {}).get('max', 0) > 0),
     ok('scrolled up, a permission dialog: the reader stays where they were', abs(d.get('afterDialog', -1) - 600) < 6),
     ok('the permission dialog offers a duration and a scope', d.get('hasSelect') is True)]
sys.exit(0 if all(r) else 1)
PY
[ "$fail" = 0 ] && echo "all good" || { echo "some checks FAILED"; exit 1; }
