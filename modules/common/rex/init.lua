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
bind_leader("ctrl+space", "s", "session.switch")
bind_leader("ctrl+space", "b", "client.activity")
