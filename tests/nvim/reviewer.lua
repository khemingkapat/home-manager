-- nvim --clean --headless -l tests/nvim/reviewer.lua
local review = dofile("nvim/lua/config/agent_repl.lua")
review.setup()
assert(vim.fn.maparg(" aC", "n") ~= "", "missing reviewer picker")
assert(vim.fn.maparg(" ac", "n") ~= "")
local code = vim.api.nvim_get_current_win()
vim.cmd("file example.lua")
vim.env.NVIM_REVIEWER = nil
local jobs, sent, pending = {}, {}, {}
local start = vim.fn.jobstart
vim.fn.executable = function() return 1 end
vim.fn.jobstart = function(cmd, opts)
  table.insert(jobs, cmd)
  local id = start({ "cat" }, opts)
  jobs[#jobs].id = id
  return id
end
vim.defer_fn = function(fn) pending[#pending + 1] = fn end
vim.fn.chansend = function(job, payload)
  table.insert(sent, payload)
  return #payload
end
local function queue(text)
  vim.api.nvim_set_current_win(code)
  vim.ui.input = function(_, cb) cb(text) end
  review.add_comment_file()
end
queue("first")
review.send_comments()
assert(jobs[1][1] == "nvim-reviewer" and jobs[1][2] == "agy")
review.toggle()
review.toggle()
assert(#jobs == 1)
vim.ui.select = function(_, _, cb) cb("codex") end
vim.fn.confirm = function() return 2 end
review.pick()
assert(#jobs == 1)
vim.fn.confirm = function() return 1 end
review.pick()
assert(#jobs == 2 and jobs[2][2] == "codex")
assert(#vim.api.nvim_list_wins() == 2)
pending[1]()
assert(#sent == 0 and review.comment_count() == 1)
vim.fn.chansend = function() return 0 end
review.send_comments()
assert(review.comment_count() == 1)
vim.fn.chansend = function(id, payload)
  assert(id == jobs[2].id and payload:find("first"))
  return #payload
end
review.send_comments()
assert(review.comment_count() == 0)
queue("second")
vim.ui.select = function(_, _, cb) cb("agy") end
review.pick()
review.toggle()
review.toggle()
assert(#jobs == 3)
vim.fn.executable = function(name) return name == "codex" and 0 or 1 end
vim.ui.select = function(_, _, cb) cb("codex") end
review.pick()
assert(#jobs == 3 and review.comment_count() == 1)
vim.fn.executable = function() return 1 end
assert(vim.fn.jobwait({ jobs[3].id }, 0)[1] == -1)
vim.env.NVIM_REVIEWER = "codex"
local fresh = dofile("nvim/lua/config/agent_repl.lua")
vim.api.nvim_set_current_win(code)
vim.ui.input = function(_, cb) cb("old") end
fresh.add_comment_file()
fresh.send_comments()
assert(jobs[4][2] == "codex")
vim.api.nvim_set_current_win(code)
vim.ui.input = function(_, cb) cb("edited") end
fresh.add_comment_file()
vim.fn.chansend = function(_, payload) assert(payload:find("old")) return #payload end
pending[#pending]()
assert(fresh.comment_count() == 1)
vim.fn.chansend = function(id, payload)
  assert(id == jobs[4].id and payload:find("edited"))
  return #payload
end
fresh.send_comments()
assert(fresh.comment_count() == 0)
local repeated = dofile("nvim/lua/config/agent_repl.lua")
vim.api.nvim_set_current_win(code)
repeated.add_comment_file()
local writes = 0
vim.fn.chansend = function(_, payload)
  writes = writes + 1
  return #payload
end
repeated.send_comments()
repeated.send_comments()
pending[#pending]()
assert(writes == 1 and repeated.comment_count() == 0)
