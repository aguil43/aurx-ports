# mini.nvim

Copia sin cambios de `lua/`, `colors/`, `doc/` y `LICENSE` de <https://github.com/nvim-mini/mini.nvim>, etiqueta
`v0.19.0`, commit `f611abdd2ce4fc5851ff971b914848c98054fe46`. Lo único añadido es `doc/tags`, el índice de la
ayuda, que genera `nvim -c "helptags src/doc"`.

No activa nada por sí solo. En `~/.config/nvim/init.lua` se enciende lo que se quiera:

```lua
require('mini.files').setup()  -- explorador:  :lua MiniFiles.open()
require('mini.pick').setup()   -- buscador:    :Pick files
require('mini.pairs').setup()  -- cierra paréntesis y comillas
require('mini.surround').setup()
vim.cmd.colorscheme('minischeme')
```

Con Neovim abierto, `:help mini.nvim` lista los módulos. En la tablet no hay `git` ni `rg`: `mini.deps` no
sirve, `mini.git` y `mini.diff` no muestran nada, y `:Pick grep_live` no funciona (`:Pick files` y `:Pick grep` sí,
más despacio).

Actualizar: copiar esas carpetas de la etiqueta nueva, rehacer `doc/tags`, y cambiar `version` y el commit de aquí.
