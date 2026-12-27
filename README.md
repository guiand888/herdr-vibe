# herdr-vibe

[![standard-readme compliant](https://img.shields.io/badge/standard--readme-OK-green.svg)](https://github.com/RichardLitt/standard-readme)

> Mistral Vibe plugin that reports agent state and resume commands to Herdr.

Companion to [herdr-mistral-vibe](https://github.com/guiand888/herdr-mistral-vibe), the Herdr plugin that starts Vibe panes. The pair makes Mistral Vibe feature-complete in Herdr: that plugin opens panes and keybindings, this one supplies sidebar state, notifications, and session restore.

Herdr has no built-in detection for Mistral Vibe. This plugin implements Herdr's agent self-reporting protocol from Vibe's hook system, so Vibe sessions get a sidebar entry, finish and decision notifications, `herdr agent wait` support, and same-pane session restore after a Herdr server restart — without patching either project.

Mapping of Vibe events to Herdr states:

| Vibe hook | Herdr report |
| --- | --- |
| `pre_tool` on `ask_user_question` | `blocked` |
| `pre_tool` on any other tool | `working` |
| `post_tool` | `working` |
| `post_agent` | `idle`, plus the session id and `vibe --resume <id>` as the resume command |

Reports go through `$HERDR_BIN_PATH pane report-agent` and are gated on `HERDR_ENV=1`, so the plugin is silent outside Herdr panes.

## Install

Requires `python3` on `PATH` and Herdr 0.7 or newer (0.9.2 or newer for session restore).

Vibe 2.26.1 resolved plugin hooks (`ai.mistral.vibe/hooks.toml`) but did not execute them. The installer therefore also registers legacy user-level entries in `$VIBE_HOME/hooks.toml`. Native plugin hooks run on Vibe 3.0.4 and newer, so installing both registrations on those versions duplicates reports. See [Vibe 3.x migration](#vibe-3x-migration) before installing on a current Vibe.

```bash
git clone https://github.com/guiand888/herdr-vibe ~/.vibe/plugins/herdr-vibe
# Only on Vibe versions before 3.0.4:
~/.vibe/plugins/herdr-vibe/install.sh
```

The legacy installer is idempotent, preserves unrelated hooks, and copies `scripts/report-herdr.py` to `$VIBE_HOME/herdr-vibe/` so reports keep working if the checkout moves. New sessions pick the hooks up at startup.

Remove the legacy user hooks and copied reporter:

```bash
~/.vibe/plugins/herdr-vibe/install.sh uninstall
```

## Vibe 3.x migration

Use exactly one reporter and one registration method for it. Mistral's built-in reporter identifies the agent as `vibe`; this plugin uses `mistral-vibe`. If both run, their reports can replace each other's pane state. Native and legacy registrations of this plugin duplicate the same reports. **Disabling a plugin does not remove its legacy user hooks.**

`HERDR_REPORT=0` is honored by Mistral's built-in reporter, but not by this plugin's native or legacy registrations. It can suppress built-in reports for one run, but it does not silence this plugin, remove registrations, or deduplicate this plugin's own native and legacy hooks. Use the migration steps below rather than treating the variable as a complete migration.

Use Vibe's local `/plugins` and `/hooks` commands to inspect the result; neither sends a message to the model. Restart Vibe after changing configuration because hooks bind when a session starts. Project or administered config layers can override user config, so verify the running session rather than relying only on the file contents.

If the companion `herdr-mistral-vibe` plugin bootstraps this integration, opt out before migrating so the next Herdr server start does not reinstall the legacy hooks. From the Herdr pane, run:

```bash
touch "$(herdr plugin config-dir herdr-vibe)/disable-vibe-integration-bootstrap"
```

This also stops automatic bootstrap updates of the integration; remove that marker to re-enable them.

### Use Mistral's built-in reporter (Vibe 3.2.1 and newer)

This is the recommended path because it covers startup, turn start, approvals, notifications, and exit.

1. Remove the third-party legacy user hooks:

   ```bash
   ~/.vibe/plugins/herdr-vibe/install.sh uninstall
   ```

2. Enable the built-in plugin and disable this plugin in `~/.vibe/config.toml`, preserving any other entries in these lists:

   ```toml
   enabled_plugins = ["herdr"]
   disabled_plugins = ["herdr-vibe"]
   ```

3. Remove any custom Herdr reporter hooks or wrapper scripts as well.
4. Restart Vibe. `/plugins` should show `herdr-vibe` under **Off**, and `/hooks` should contain only `herdr:` reporter hooks. With Vibe 3.2.9 and no custom hooks, the expected count is 8.

### Keep this third-party reporter

1. Remove `"herdr"` from `enabled_plugins` and disable the built-in plugin, preserving other entries:

   ```toml
   disabled_plugins = ["herdr"]
   ```

2. On Vibe 3.0.4 and newer, run `~/.vibe/plugins/herdr-vibe/install.sh uninstall` and rely on the enabled plugin copy alone. On older versions, run `~/.vibe/plugins/herdr-vibe/install.sh` instead so the legacy user hooks are registered.
3. Remove any custom Herdr reporter hooks or wrapper scripts as well.
4. Restart Vibe. `/plugins` should show `herdr` under **Off**, and `/hooks` should contain only `herdr-vibe:` plugin hooks, with no legacy user block. With Vibe 3.2.9 and no custom hooks, the expected count is 4.

The counts above describe the current hooks; custom hooks add to them. The important checks are one active reporter and one registration method.

## Usage

Run `vibe` inside a Herdr pane. Herdr then shows the `mistral-vibe` agent with its state:

```bash
herdr agent list
herdr pane get "$HERDR_PANE_ID"
```

Known limitations:

- This plugin registers no `pre_agent` hook, so `working` is reported from the first tool call of a turn onward. While the model generates text without calling tools, the panel keeps the previous state; a turn with no tool calls shows no `working` at all.
- This plugin does not register an approval-notification hook, so tool-approval prompts are not reported as `blocked`; only questions (`ask_user_question`) are.
- The agent appears in the panel only after the first report, which is the first tool call or the end of the first turn — not at process start.
- This plugin registers no `session_end` hook, so pane release is left to Herdr's idle-shell cleanup.
- Windows is not supported; the hooks invoke `python3` through the system shell.

## Maintainers

Guillaume Andre \<mail@guillaumea.fr\>

## Contributing

Issues and pull requests welcome. Run the regression tests with:

```bash
tests/install-warnings.sh
tests/report-env-scope.sh
```

## License

AGPL-3.0-only © 2026 Guillaume Andre
