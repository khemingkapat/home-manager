-- Rex keybindings (managed by Home Manager)
-- Leader convention: Ctrl+t for Tabs, Ctrl+p for Panes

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

local function run_picker(ctx, mode, label)
  local sid = resolve_session_id(ctx)
  if not sid then
    return nil, nil
  end
  local home = os.getenv("HOME") or ""
  local cmd = home .. "/.nix-profile/bin/rex-pick"
  local out_file = "/tmp/rex-pick-" .. mode .. "-" .. tostring(os.time()) .. "-" .. tostring(math.random(10000, 99999))
  os.remove(out_file)

  local created = rex.call("session.new_layer", {
    session_id = sid,
    bounds = { 0.18, 0.18, 0.64, 0.55 },
    focus = true,
    layout = {
      block = {
        flavor = "com.superlogical.terminal.shell",
        label = label,
        options = {
          shell = "none",
          command = { cmd, mode, out_file, sid },
        },
      },
    },
  })

  local picker_block = created and created.block_ids and created.block_ids[1]
  if picker_block then
    pcall(rex.wait, "child_exited", { block_id = picker_block })
  end

  local f = io.open(out_file, "r")
  if not f then
    return nil, sid
  end
  local line = f:read("*l")
  f:close()
  os.remove(out_file)
  return line, sid
end

rex.action({
  name = "pick_block",
  title = "Switch block / tab (fzf)",
  run = function(ctx)
    local line, sid = run_picker(ctx, "blocks", "pick-block")
    if not line or line == "" then
      return
    end
    local target_window, target_block = line:match("^([^\t]+)\t([^\t]+)$")
    if target_block and target_block ~= "" then
      pcall(rex.call, "session.focus_block", {
        session_id = sid,
        block_id = target_block,
      })
    end
    if target_window and target_window ~= "" then
      rex.client.queue("session.select", {
        session_id = sid,
        window_id = target_window,
      })
    end
  end,
})

rex.action({
  name = "pick_session",
  title = "Switch session (fzf)",
  run = function(ctx)
    local line = run_picker(ctx, "sessions", "pick-session")
    if not line or line == "" then
      return
    end
    rex.client.queue("session.select", {
      session_id = line,
    })
  end,
})

bind_leader("ctrl+space", "s", "pick_session")
bind_leader("ctrl+space", "b", "pick_block")
