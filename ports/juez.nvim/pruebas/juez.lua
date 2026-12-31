-- Neovim con el port instalado y sin configuración: lo lanza tools/probar.py. Las pruebas completas, con
-- compiladores, están en el repositorio del plugin; aquí la solución es un script, para no depender de ellos.
assert(vim.fn.exists(':Juez') == 2, 'no existe :Juez')
vim.cmd('help juez')
assert(vim.bo.buftype == 'help')
vim.cmd('close')

local juez = require('juez')
juez.setup({ time_limit = 1000, languages = { sh = { run = { 'sh', '$source' } } } })
local codigo = vim.env.HOME .. '/suma.sh'
vim.fn.writefile({ 'read a b', 'while [ "$a" = 0 ]; do :; done', 'echo $((a + b))', 'exit $((a == 7))' }, codigo)
vim.fn.mkdir(vim.env.HOME .. '/.juez')
local casos = { { input = '1 2\n', expected = '3' }, { input = '1 2\n', expected = '4' }, { input = '7 1\n', expected = '8' }, { input = '0 1\n', expected = '1' } }
vim.fn.writefile({ vim.json.encode({ cases = casos }) }, vim.env.HOME .. '/.juez/suma.sh.json')
vim.cmd.edit(codigo)
vim.bo.filetype = 'sh'

local sesion
juez.run(nil, function(s) sesion = s end)
assert(vim.wait(20000, function() return sesion ~= nil end), 'no terminó')
local veredictos = {}
for i = 1, 4 do
  veredictos[i] = sesion.results[i] and sesion.results[i].verdict or '-'
end
assert(table.concat(veredictos, ' ') == 'AC WA RE TLE', table.concat(veredictos, ' '))
