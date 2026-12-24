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

-- ── Finders (Ctrl+Space leader) ──────────────────────────────────────────────
rex.action({
  name = "pick_block",
  title = "Switch block / tab",
  run = function(ctx)
    local sid = (ctx and ctx.session_id) or rex.session_id
    if not sid then
      local res = rex.call("session.list")
      local list = (res and res.sessions) or {}
      if #list > 0 then
        sid = list[1].session_id
      end
    end
    if not sid then
      return
    end
    local view = rex.call("session.view", { session_id = sid })
    if not view then
      return
    end
    local items = {}
    for wi, win in ipairs(view.windows or {}) do
      for _, layer in ipairs(win.layers or {}) do
        local is_float = (layer.kind == "floating")
        for _, blk in ipairs(layer.blocks or {}) do
          local label = win.label or blk.label or "block"
          local detail = is_float and "floating" or (blk.label or "")
          table.insert(items, {
            id = blk.block_id,
            title = tostring(wi) .. ": " .. label,
            detail = detail,
          })
        end
      end
    end
    if #items == 0 then
      return
    end
    local choice = rex.ui.pick({
      title = "Switch block / tab",
      placeholder = "Filter tabs & blocks...",
      items = items,
    })
    if not choice then
      return
    end
    local target = (type(choice) == "table" and (choice.id or choice.value)) or choice
    if type(target) == "string" and target ~= "" then
      rex.call("session.focus_block", {
        session_id = sid,
        block_id = target,
      })
    end
  end,
})

bind_leader("ctrl+space", "s", "session.switch")
bind_leader("ctrl+space", "b", "pick_block")
