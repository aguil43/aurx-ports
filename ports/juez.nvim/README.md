# juez.nvim (beta)

Copia sin cambios de `lua/`, `plugin/`, `doc/` y `LICENSE` de <https://github.com/aguil43/juez.nvim>, etiqueta
`v0.1.0-beta`, commit `4421fdb43aa34b7787e4fe7f02414282ede0d38f`. Lo único añadido es `doc/tags`, el índice de la
ayuda, que genera `nvim -c "helptags src/doc"`. Los cambios se hacen allí, no aquí.

```sh
aurx install juez.nvim
aurx install gcc        # para C y C++; para Python, aurx install python
nvim a.cpp              # y dentro, :Juez
```

`:help juez` y el README del proyecto explican el resto.

**Beta:** probado en un PC; falta probarlo en la tablet.

Actualizar: copiar esas carpetas de la etiqueta nueva, rehacer `doc/tags`, y cambiar `version` y el commit de aquí.
