# Vectopen MCP (0.2.0)

In-app MCP server at `http://127.0.0.1:6520/mcp`, token-protected
(Preferences › AI integrations). Localhost only.

## Principle: touch only what was asked, spend few tokens

- **Short ids**: `@Page/Object` (or `@Object` when the name is unique on the
  active page). Absolute `/root/…` paths still work.
- Every tool acts **only** on the given `ids` (else the selection) and
  returns **only** what changed or was requested.
- Reading or writing properties does **not** change the user's selection.
- Each change is **one** undo step.

## Tools

`find`, `tree`, `get`, `set` (several props, one undo step, converts `#hex`
and `[x,y]`), `action` (menu actions: group, booleans, text on path, 3D,
align…), `api` (the whole scripting API; no method = reference), `settings`
(UI mode, theme, language, grid, snapping, cursor, autosave…), `addons`
(list/enable/disable/reload), `script` (list/run; run needs “Allow scripts”).
The 0.1 tools remain.

## Scripts

A script is arbitrary code, so running it over MCP is **off** by default:
enable Preferences › AI integrations › “Allow scripts”. No MCP tool can turn
it on. The whole script is one undo step; if it fails nothing changes.

Test: `test/e2e/mcp_tools_ext_e2e.gd`.
