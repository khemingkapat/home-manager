-- small terminal
vim.keymap.set("n", "<space>st", function()
  vim.cmd.vnew()
  vim.cmd.term()
  vim.cmd.wincmd("J")
  vim.api.nvim_win_set_height(0, 7)
end, { desc = "Open small terminal" })

vim.keymap.set("t", "<esc><esc>", function()
  vim.api.nvim_win_close(0, true)
end, { desc = "Close terminal window" })

vim.keymap.set("v", "yy", '"+y', { desc = "Yank to system clipboard" })
