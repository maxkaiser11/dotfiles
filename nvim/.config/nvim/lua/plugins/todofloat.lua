-- Per-project todo list in a floating window (local plugin, see local/todofloat.nvim)
return {
  dir = vim.fn.stdpath("config") .. "/local/todofloat.nvim",
  name = "todofloat.nvim",
  main = "todofloat",
  cmd = { "Todos", "TodoAdd" },
  keys = {
    { "<leader>tt", function() require("todofloat").toggle() end, desc = "Todos (project)" },
    { "<leader>ta", function() require("todofloat").add() end, desc = "Add todo" },
  },
  opts = {},
}
