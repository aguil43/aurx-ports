-- Neovim con el port instalado y sin configuración: lo lanza tools/probar.py.
local raiz = vim.env.HOME .. '/.local/share/nvim/site/pack/mini.nvim/start/mini.nvim'

-- Neovim lo encuentra solo, sin init.lua.
assert(vim.tbl_contains(vim.api.nvim_list_runtime_paths(), raiz), 'no está en runtimepath')

-- Todos los módulos cargan y se activan. mini.deps instala con git, que en la tablet no existe.
local activados = 0
for archivo in vim.fs.dir(raiz .. '/lua/mini') do
  local nombre = archivo:gsub('%.lua$', '')
  if nombre ~= 'init' then
    local modulo = require('mini.' .. nombre)
    -- base16 y hues son paletas: piden colores.
    if nombre ~= 'deps' and nombre ~= 'base16' and nombre ~= 'hues' then
      modulo.setup()
      activados = activados + 1
    end
  end
end
assert(activados > 40, 'solo se activaron ' .. activados)
assert(vim.v.errmsg == '', vim.v.errmsg)

-- Editar de verdad: comentar con gcc y rodear con sa.
vim.cmd('enew | setfiletype lua')
vim.bo.commentstring = '-- %s'
vim.api.nvim_buf_set_lines(0, 0, -1, true, { 'local a = 1' })
vim.cmd('normal gcc')
assert(vim.api.nvim_get_current_line() == '-- local a = 1', vim.api.nvim_get_current_line())
vim.api.nvim_buf_set_lines(0, 0, -1, true, { 'hola' })
vim.cmd('normal saiw)')
assert(vim.api.nvim_get_current_line() == '(hola)', vim.api.nvim_get_current_line())

-- El buscador trabaja sin rg, fd ni git.
vim.env.PATH = '/nada'
vim.fn.writefile({ 'x' }, vim.env.HOME .. '/buscado.txt')
local elementos
vim.defer_fn(function()
  vim.wait(5000, function() return #(MiniPick.get_picker_items() or {}) > 0 end)
  elementos = MiniPick.get_picker_items()
  MiniPick.stop()
end, 50)
MiniPick.builtin.files({ tool = 'fallback' }, { source = { cwd = vim.env.HOME } })
assert(vim.tbl_contains(elementos or {}, 'buscado.txt'), 'el buscador no encuentra archivos')

-- Temas y ayuda.
vim.cmd('colorscheme minischeme')
vim.cmd('help mini.nvim')
assert(vim.bo.buftype == 'help')
