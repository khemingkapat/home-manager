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
bind_leader("ctrl+p", "f", "toggle_floating")
bind_leader("ctrl+p", "shift+f", "pane.float")
bind_leader("ctrl+p", "r", "pane.split.right")
bind_leader("ctrl+p", "d", "pane.split.down")
bind_leader("ctrl+p", "h", "pane.focus.left")
bind_leader("ctrl+p", "j", "pane.focus.down")
bind_leader("ctrl+p", "k", "pane.focus.up")
bind_leader("ctrl+p", "l", "pane.focus.right")
bind_leader("ctrl+p", "z", "pane.zoom")
bind_leader("ctrl+p", "x", "pane.close")

-- ── Shared Helpers ───────────────────────────────────────────────────────────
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

local function block_cwd(sid, block_id)
  if not block_id then
    return nil
  end
  local ok, res = pcall(rex.call, "com.superlogical.terminal.pwd", {
    session_id = sid,
    block_id = block_id,
    args = {},
  })
  if not ok or not res or not res.pwd or res.pwd == "" then
    return nil
  end
  local pwd = res.pwd
  if pwd:sub(1, 7) == "file://" then
    pwd = pwd:gsub("^file://[^/]*", "")
    pwd = pwd:gsub("%%(%x%x)", function(h)
      return string.char(tonumber(h, 16))
    end)
  end
  return pwd ~= "" and pwd or nil
end

rex.action({
  name = "toggle_floating",
  title = "Toggle floating pane (hide / restore / create)",
  run = function(ctx)
    local sid = resolve_session_id(ctx)
    if not sid then
      return
    end
    local view = rex.call("session.view", { session_id = sid })
    if not view or not view.active_window_id then
      return
    end

    local win
    for _, w in ipairs(view.windows or {}) do
      if w.window_id == view.active_window_id then
        win = w
        break
      end
    end
    if not win then
      return
    end

    local visible, minimized = {}, {}
    for _, layer in ipairs(win.layers or {}) do
      if layer.kind == "floating" then
        if layer.state == "minimized" then
          minimized[#minimized + 1] = layer.layer_id
        else
          visible[#visible + 1] = layer.layer_id
        end
      end
    end

    if #visible > 0 then
      for _, lid in ipairs(visible) do
        pcall(rex.call, "session.set_layer_state", {
          session_id = sid,
          layer_id = lid,
          state = "minimized",
        })
      end
    elseif #minimized > 0 then
      rex.call("session.set_layer_state", {
        session_id = sid,
        layer_id = minimized[#minimized],
        state = "normal",
        focus = true,
      })
    else
      local cwd = block_cwd(sid, win.focused_block_id)
      local block = { flavor = "com.superlogical.terminal.shell" }
      if cwd then
        block.options = { cwd = cwd }
      end
      rex.call("session.new_layer", {
        session_id = sid,
        window_id = win.window_id,
        bounds = { 0.10, 0.10, 0.80, 0.78 },
        focus = true,
        layout = { block = block },
      })
    end
  end,
})

-- ── Finders (Ctrl+Space leader — centered floating fzf pickers) ──────────────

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
