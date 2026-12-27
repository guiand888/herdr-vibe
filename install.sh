#!/bin/sh
# Install or remove herdr-vibe reporting hooks for the Mistral Vibe CLI.
#
# Vibe 2.26.1 resolved plugin hooks (ai.mistral.vibe/hooks.toml) but did not
# execute them, so this installer also wires the same hooks as user-level
# entries in $VIBE_HOME/hooks.toml. Native plugin hooks run on Vibe 3.0.4+;
# current versions warn about duplicate registrations instead of silently
# installing both. Remove the user-level entries when migrating to plugin-only.
#
# Usage:
#   ./install.sh            install the reporting hooks
#   ./install.sh uninstall  remove them
set -eu

PLUGIN_ROOT=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd -P)
VIBE_HOME_DIR=${VIBE_HOME:-"$HOME/.vibe"}
HOOKS_FILE="$VIBE_HOME_DIR/hooks.toml"
ASSET_DIR="$VIBE_HOME_DIR/herdr-vibe"
REPORT="$ASSET_DIR/report-herdr.py"
SOURCE_REPORT="$PLUGIN_ROOT/scripts/report-herdr.py"

BEGIN_MARKER='# >>> herdr-vibe >>>'
END_MARKER='# <<< herdr-vibe <<<'

version_at_least() {
  awk -v have="$1" -v want="$2" 'BEGIN {
    split(have, have_parts, "[.]")
    split(want, want_parts, "[.]")
    for (i = 1; i <= 3; i++) {
      if ((have_parts[i] + 0) > (want_parts[i] + 0)) exit 0
      if ((have_parts[i] + 0) < (want_parts[i] + 0)) exit 1
    }
    exit 0
  }'
}

warn_about_vibe_version() {
  command -v vibe >/dev/null 2>&1 || return 0
  version=$(vibe --version 2>/dev/null | awk 'NR == 1 { print $2 }')
  [ -n "$version" ] || return 0

  if version_at_least "$version" 3.0.4; then
    echo "warning: Vibe $version runs native plugin hooks. When this checkout is installed and enabled as a Vibe plugin, the legacy user hooks installed below duplicate those reports." >&2
    echo "warning: choose one registration method; see 'Vibe 3.x migration' in README.md." >&2
  fi
  if version_at_least "$version" 3.2.1; then
    echo "warning: Vibe $version includes the built-in herdr reporter. If both reporters are enabled, their state reports can overwrite each other; see 'Vibe 3.x migration' in README.md." >&2
  fi
}

remove_block() {
  [ -f "$HOOKS_FILE" ] || return 0
  awk -v begin="$BEGIN_MARKER" -v end="$END_MARKER" '
    $0 == begin { skip = 1 }
    !skip { print }
    $0 == end { skip = 0 }
  ' "$HOOKS_FILE" > "$HOOKS_FILE.tmp" && mv "$HOOKS_FILE.tmp" "$HOOKS_FILE"
}

install() {
  command -v python3 >/dev/null 2>&1 || {
    echo "error: python3 is required on PATH" >&2
    exit 1
  }
  warn_about_vibe_version
  case "$PLUGIN_ROOT" in
    *\'*) echo "error: plugin path contains an apostrophe: $PLUGIN_ROOT" >&2; exit 1 ;;
  esac
  mkdir -p "$VIBE_HOME_DIR" "$ASSET_DIR"
  cp "$SOURCE_REPORT" "$REPORT"
  remove_block
  cat >> "$HOOKS_FILE" <<EOF

$BEGIN_MARKER
# Managed by herdr-vibe (https://github.com/guiand888/herdr-vibe).
# Edit or remove with: ./install.sh uninstall

[[hooks]]
name = "herdr-vibe-report-blocked"
type = "pre_tool"
match = "ask_user_question"
command = "python3 '$REPORT' blocked"
timeout = 10.0

[[hooks]]
name = "herdr-vibe-report-working"
type = "pre_tool"
match = "re:^(?!ask_user_question\$).*$"
command = "python3 '$REPORT' working"
timeout = 10.0

[[hooks]]
name = "herdr-vibe-report-tool-done"
type = "post_tool"
command = "python3 '$REPORT' working"
timeout = 10.0

[[hooks]]
name = "herdr-vibe-report-idle"
type = "post_agent"
command = "python3 '$REPORT' idle"
timeout = 10.0
$END_MARKER
EOF
  echo "installed herdr-vibe hooks in $HOOKS_FILE"
  echo "report script: $REPORT"
}

uninstall() {
  remove_block
  rm -rf "$ASSET_DIR"
  echo "removed herdr-vibe hooks from $HOOKS_FILE"
  echo "removed $ASSET_DIR"
}

case "${1:-install}" in
  install) install ;;
  uninstall) uninstall ;;
  *) echo "usage: $0 [install|uninstall]" >&2; exit 2 ;;
esac
