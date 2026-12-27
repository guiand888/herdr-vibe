#!/bin/sh
# Verify HERDR_REPORT scope without a real Herdr socket or model turn.
set -eu

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
REPO_ROOT=$(CDPATH='' cd -- "$SCRIPT_DIR/.." && pwd)
PYTHON_BIN=${PYTHON_BIN:-$(command -v python3)}
ORIGINAL_PATH=$PATH
TMP_ROOT=$(mktemp -d "${TMPDIR:-/tmp}/herdr-vibe-report-env.XXXXXX")

cleanup() {
  status=$?
  trap - EXIT INT TERM
  chmod -R u+w "$TMP_ROOT" 2>/dev/null || true
  rm -rf "$TMP_ROOT"
  exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

cat > "$TMP_ROOT/herdr" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >> "$HERDR_FAKE_LOG"
EOF
chmod +x "$TMP_ROOT/herdr"
cat > "$TMP_ROOT/payload.json" <<'EOF'
{"hook_event_name":"pre_tool","session_id":"session123"}
EOF

run_report() {
  name=$1
  herdr_env=$2
  report=$3
  log="$TMP_ROOT/$name.log"
  : > "$log"
  env -i \
    PATH="$ORIGINAL_PATH" \
    HOME="$TMP_ROOT" \
    HERDR_ENV="$herdr_env" \
    HERDR_PANE_ID=w1:p1 \
    HERDR_BIN_PATH="$TMP_ROOT/herdr" \
    HERDR_REPORT="$report" \
    HERDR_FAKE_LOG="$log" \
    "$PYTHON_BIN" "$REPO_ROOT/scripts/report-herdr.py" working \
    < "$TMP_ROOT/payload.json"
}

run_report report-zero 1 0
run_report outside-herdr 0 1

[ ! -s "$TMP_ROOT/outside-herdr.log" ] || {
  echo 'not ok - reporter ran outside Herdr' >&2
  exit 1
}

"$PYTHON_BIN" - "$TMP_ROOT/report-zero.log" <<'PY'
import shlex
import sys

lines = open(sys.argv[1]).read().splitlines()
assert len(lines) == 1, f"expected one report with HERDR_REPORT=0, got {len(lines)}"
argv = shlex.split(lines[0])
def value(flag):
    return argv[argv.index(flag) + 1]
assert value('--source') == 'herdr-vibe'
assert value('--agent') == 'mistral-vibe'
assert value('--state') == 'working'
assert value('--agent-session-id') == 'session123'
PY

printf 'ok - HERDR_REPORT=0 does not silence this reporter; HERDR_ENV gate still applies\n'
