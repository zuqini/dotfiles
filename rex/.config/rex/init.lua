rex.bind("cmd+k", "com.superlogical.terminal.clear")
rex.bind("shift+cmd+k", "session.switch")

-- tmux (prefix ctrl+a)
rex.bind("ctrl+a>ctrl+a", "pane.send_key", { key = "ctrl+a" })
rex.bind("ctrl+a>shift+'", "pane.split", { direction = "down" })
rex.bind("ctrl+a>shift+5", "pane.split", { direction = "right" })
rex.bind("ctrl+a>c", "client.tab.new")
rex.bind("ctrl+a>k", "pane.send_key", { key = "ctrl+l" })

-- zellij: its default mode is locked, so locked is Rex with no mode active and
-- zellij's normal mode (reached with ctrl+a) is the ctrl+a sequence.
rex.action{
  name  = "then_normal",
  title = "Run an action and return to normal mode",
  args  = { action = "string", args = "object?" },
  run   = function(ctx, args)
    rex.client.queue(args.action, args.args or {})
    rex.client.queue("client.mode.exit_all")
  end,
}

local directions = { left = "left", down = "down", up = "up", right = "right" }
local vi = { h = "left", j = "down", k = "up", l = "right" }

for key, direction in pairs(directions) do
  rex.bind("alt+" .. key, "pane.focus", { direction = direction })
end
for key, direction in pairs(vi) do
  rex.bind("alt+" .. key, "pane.focus", { direction = direction })
end
rex.bind("alt+i", "client.tab.move", { direction = "backward" })
rex.bind("alt+o", "client.tab.move", { direction = "forward" })
rex.bind("alt+n", "pane.split", { direction = "auto" })

rex.bind("ctrl+a>l", "com.superlogical.terminal.clear")
rex.bind("ctrl+a>enter", "client.mode.exit_all")
rex.bind("ctrl+a>esc", "client.mode.exit_all")
rex.bind("ctrl+a>p", "client.mode.enter", { name = "pane" })
rex.bind("ctrl+a>t", "client.mode.enter", { name = "tab" })
rex.bind("ctrl+a>r", "client.mode.enter", { name = "resize" })
rex.bind("ctrl+a>m", "client.mode.enter", { name = "move" })
rex.bind("ctrl+a>s", "client.mode.enter", { name = "scroll" })
rex.bind("ctrl+a>o", "client.mode.enter", { name = "session" })

local modes = { "pane", "tab", "resize", "move", "scroll", "session" }
local switches = {
  m = { mode = "move", from = { "pane", "tab", "resize", "scroll", "session" } },
  o = { mode = "session", from = { "pane", "tab", "resize", "move", "scroll" } },
  t = { mode = "tab", from = { "pane", "resize", "move", "scroll", "session" } },
  p = { mode = "pane", from = { "resize", "tab", "scroll" } },
  s = { mode = "scroll", from = { "resize", "move" } },
  r = { mode = "resize", from = { "move", "scroll", "session" } },
}

for _, mode in ipairs(modes) do
  rex.mode(mode, { exclusive = true })
  rex.bind(mode .. "/enter", "client.mode.exit_all")
  rex.bind(mode .. "/esc", "client.mode.exit_all")
end
for key, switch in pairs(switches) do
  for _, mode in ipairs(switch.from) do
    rex.bind(mode .. "/" .. key, "client.mode.enter", { name = switch.mode })
  end
end

-- zellij leaves each mode for normal on the key that entered it
rex.bind("pane/p", "client.mode.exit_all")
rex.bind("tab/t", "client.mode.exit_all")
rex.bind("resize/r", "client.mode.exit_all")
rex.bind("move/m", "client.mode.exit_all")
rex.bind("scroll/s", "client.mode.exit_all")
rex.bind("session/o", "client.mode.exit_all")

for key, direction in pairs(directions) do
  rex.bind("pane/" .. key, "pane.focus", { direction = direction })
  rex.bind("resize/" .. key, "pane.resize", { direction = direction })
  rex.bind("move/" .. key, "pane.move", { direction = direction })
  rex.bind("scroll/alt+" .. key, "then_normal", { action = "pane.focus", args = { direction = direction } })
end
for key, direction in pairs(vi) do
  rex.bind("pane/" .. key, "pane.focus", { direction = direction })
  rex.bind("resize/" .. key, "pane.resize", { direction = direction })
  rex.bind("move/" .. key, "pane.move", { direction = direction })
  rex.bind("scroll/alt+" .. key, "then_normal", { action = "pane.focus", args = { direction = direction } })
end

rex.bind("pane/c", "then_normal", { action = "pane.rename" })
rex.bind("pane/d", "then_normal", { action = "pane.split", args = { direction = "down" } })
rex.bind("pane/f", "then_normal", { action = "pane.zoom" })
rex.bind("pane/n", "then_normal", { action = "pane.split", args = { direction = "auto" } })
rex.bind("pane/r", "then_normal", { action = "pane.split", args = { direction = "right" } })
rex.bind("pane/x", "then_normal", { action = "pane.close" })
rex.bind("pane/tab", "pane.focus_next")

for _, key in ipairs({ "left", "up", "h", "k" }) do
  rex.bind("tab/" .. key, "client.tab.previous")
end
for _, key in ipairs({ "right", "down", "l", "j" }) do
  rex.bind("tab/" .. key, "client.tab.next")
end
for index = 1, 9 do
  rex.bind("tab/" .. index, "then_normal", { action = "client.tab.goto", args = { index = index } })
end
rex.bind("tab/b", "then_normal", { action = "pane.move_to_new_tab" })
rex.bind("tab/n", "then_normal", { action = "client.tab.new" })
rex.bind("tab/r", "then_normal", { action = "client.tab.rename" })
rex.bind("tab/x", "then_normal", { action = "client.tab.close" })

rex.bind("scroll/pagedown", "client.scroll.page_down")
rex.bind("scroll/pageup", "client.scroll.page_up")
rex.bind("scroll/left", "client.scroll.page_up")
rex.bind("scroll/right", "client.scroll.page_down")
rex.bind("scroll/down", "client.scroll.lines", { count = 1 })
rex.bind("scroll/up", "client.scroll.lines", { count = -1 })
rex.bind("scroll/ctrl+b", "client.scroll.page_up")
rex.bind("scroll/ctrl+f", "client.scroll.page_down")
rex.bind("scroll/ctrl+c", "then_normal", { action = "client.scroll.bottom" })
rex.bind("scroll/d", "client.scroll.pages", { count = 0.5 })
rex.bind("scroll/u", "client.scroll.pages", { count = -0.5 })
rex.bind("scroll/h", "client.scroll.page_up")
rex.bind("scroll/l", "client.scroll.page_down")
rex.bind("scroll/j", "client.scroll.lines", { count = 1 })
rex.bind("scroll/k", "client.scroll.lines", { count = -1 })
