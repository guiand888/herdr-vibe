#!/bin/sh
# Test Vibe-version migration warnings without starting Vibe or Herdr.
set -eu

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
REPO_ROOT=$(CDPATH='' cd -- "$SCRIPT_DIR/.." && pwd)
ORIGINAL_PATH=$PATH
TMP_ROOT=$(mktemp -d "${TMPDIR:-/tmp}/herdr-vibe-install-warnings.XXXXXX")
CASE_DIR=""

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

fail() {
  printf 'not ok - %s\n' "$*" >&2
  if [ -n "$CASE_DIR" ] && [ -d "$CASE_DIR" ]; then
    for file in "$CASE_DIR/stdout" "$CASE_DIR/stderr"; do
      if [ -f "$file" ]; then
        printf '%s\n' "--- $file ---" >&2
        cat "$file" >&2
      fi
    done
  fi
  exit 1
}

assert_contains() {
  grep -F -- "$2" "$1" >/dev/null 2>&1 || fail "$1 does not contain: $2"
}

assert_not_contains() {
  if grep -F -- "$2" "$1" >/dev/null 2>&1; then
    fail "$1 unexpectedly contains: $2"
  fi
}

new_case() {
  CASE_DIR="$TMP_ROOT/$1"
  mkdir -p "$CASE_DIR/bin" "$CASE_DIR/home" "$CASE_DIR/vibe-home"
  cat > "$CASE_DIR/bin/vibe" <<'EOF'
#!/bin/sh
printf 'vibe %s\n' "$FAKE_VIBE_VERSION"
EOF
  chmod +x "$CASE_DIR/bin/vibe"
  cat > "$CASE_DIR/vibe-home/hooks.toml" <<'EOF'
[[hooks]]
name = "unrelated-hook"
type = "post_agent"
command = "true"
EOF
  cat > "$CASE_DIR/vibe-home/config.toml" <<'EOF'
enabled_plugins = ["herdr"]
enable_telemetry = false
EOF
  cp "$CASE_DIR/vibe-home/config.toml" "$CASE_DIR/config.before"
}

run_installer() {
  env \
    PATH="$CASE_DIR/bin:$ORIGINAL_PATH" \
    HOME="$CASE_DIR/home" \
    VIBE_HOME="$CASE_DIR/vibe-home" \
    FAKE_VIBE_VERSION="$1" \
    "$REPO_ROOT/install.sh" "${2:-install}" \
    >"$CASE_DIR/stdout" 2>"$CASE_DIR/stderr"
  cmp "$CASE_DIR/config.before" "$CASE_DIR/vibe-home/config.toml" \
    || fail 'installer changed Vibe plugin configuration'
}

assert_managed_block() {
  count=$(grep -c '^# >>> herdr-vibe >>>$' "$CASE_DIR/vibe-home/hooks.toml" || true)
  [ "$count" -eq 1 ] || fail "expected one managed block, found $count"
  assert_contains "$CASE_DIR/vibe-home/hooks.toml" 'name = "unrelated-hook"'
}

new_case old
run_installer 2.26.1
assert_not_contains "$CASE_DIR/stderr" 'warning:'
assert_managed_block

new_case native-before
run_installer 3.0.3
assert_not_contains "$CASE_DIR/stderr" 'warning:'
assert_managed_block

new_case native-boundary
run_installer 3.0.4
assert_contains "$CASE_DIR/stderr" 'Vibe 3.0.4 runs native plugin hooks'
assert_contains "$CASE_DIR/stderr" 'choose one registration method'
assert_not_contains "$CASE_DIR/stderr" 'built-in herdr reporter'
assert_managed_block

new_case builtin-before
run_installer 3.2.0
assert_contains "$CASE_DIR/stderr" 'Vibe 3.2.0 runs native plugin hooks'
assert_not_contains "$CASE_DIR/stderr" 'built-in herdr reporter'
assert_managed_block

new_case builtin-boundary
run_installer 3.2.1
assert_contains "$CASE_DIR/stderr" 'Vibe 3.2.1 runs native plugin hooks'
assert_contains "$CASE_DIR/stderr" 'Vibe 3.2.1 includes the built-in herdr reporter'
assert_not_contains "$CASE_DIR/stdout" 'warning:'
assert_managed_block

# Reinstalling remains idempotent, and uninstall removes only our block/assets.
run_installer 3.2.1
assert_managed_block
run_installer 3.2.1 uninstall
assert_not_contains "$CASE_DIR/vibe-home/hooks.toml" '# >>> herdr-vibe >>>'
assert_contains "$CASE_DIR/vibe-home/hooks.toml" 'name = "unrelated-hook"'
[ ! -e "$CASE_DIR/vibe-home/herdr-vibe" ] || fail 'uninstall left the copied reporter directory'

printf 'ok - migration warnings, version boundaries, idempotence, and uninstall\n'
