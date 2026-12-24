-- Rex keybindings (managed by Home Manager)
-- Leader convention: Ctrl+t for Tabs, Ctrl+p for Panes, Ctrl+Space for Finders

local function bind_leader(prefix, key, action, args)
  local seq = prefix .. ">" .. key
  if args ~= nil then
    rex.bind(seq, action, args)
  else
    rex.bind(seq, action)
  end
end

-- ── Tabs (Ctrl+t leader) ─────────────────────────────────────────────────────
for i = 1, 9 do
  bind_leader("ctrl+t", tostring(i), "client.tab.goto", { index = i })
end
bind_leader("ctrl+t", "n", "client.tab.new")
bind_leader("ctrl+t", "x", "client.tab.close")
bind_leader("ctrl+t", "r", "client.tab.rename")
bind_leader("ctrl+t", "h", "client.tab.previous")
bind_leader("ctrl+t", "l", "client.tab.next")

-- ── Panes (Ctrl+p leader) ────────────────────────────────────────────────────
bind_leader("ctrl+p", "f", "pane.float")
bind_leader("ctrl+p", "shift+f", "pane.new_floating")
bind_leader("ctrl+p", "r", "pane.split.right")
bind_leader("ctrl+p", "d", "pane.split.down")
bind_leader("ctrl+p", "h", "pane.focus.left")
bind_leader("ctrl+p", "j", "pane.focus.down")
bind_leader("ctrl+p", "k", "pane.focus.up")
bind_leader("ctrl+p", "l", "pane.focus.right")
bind_leader("ctrl+p", "z", "pane.zoom")
bind_leader("ctrl+p", "x", "pane.close")

-- ── Finders (Ctrl+Space leader — centered floating fzf pickers) ──────────────
local function resolve_session_id(ctx)
  local sid = (ctx and ctx.session_id) or rex.session_id
  if not sid then
    local res = rex.call("session.list")
    local list = (res and res.sessions) or {}
    if #list > 0 then
      sid = list[1].session_id
    end
  end
  return sid
end

local function open_picker(ctx, mode, arg2, arg3, label)
  local sid = resolve_session_id(ctx)
  if not sid then
    return
  end
  local home = os.getenv("HOME") or ""
  local cmd = home .. "/.nix-profile/bin/rex-pick"
  rex.call("session.new_layer", {
    session_id = sid,
    bounds = { 0.08, 0.10, 0.84, 0.78 },
    focus = true,
    layout = {
      block = {
        flavor = "com.superlogical.terminal.shell",
        label = label,
        options = {
          shell = "none",
          command = { cmd, mode, arg2 or "", arg3 or "" },
        },
      },
    },
  })
end

rex.action({
  name = "pick_block",
  title = "Switch block / tab (fzf)",
  run = function(ctx)
    local sid = resolve_session_id(ctx)
    local cid = (ctx and ctx.client_id) or ""
    open_picker(ctx, "blocks", sid, cid, "pick-block")
  end,
})

rex.action({
  name = "pick_session",
  title = "Switch session (fzf)",
  run = function(ctx)
    local cid = (ctx and ctx.client_id) or ""
    open_picker(ctx, "sessions", cid, "", "pick-session")
  end,
})

bind_leader("ctrl+space", "s", "pick_session")
bind_leader("ctrl+space", "b", "pick_block")
