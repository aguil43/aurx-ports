#!/bin/bash
# Lo que probar.py --todo necesita en Ubuntu: shells, toybox y la misma versión de Neovim que lleva la app.
set -euo pipefail
sudo apt-get update -qq
sudo apt-get install -y -qq --no-install-recommends busybox dash mksh shellcheck toybox
nvim="$RUNNER_TEMP/nvim"
mkdir "$nvim"
curl -fsSL --retry 3 -o "$nvim.tar.gz" \
    https://github.com/neovim/neovim/releases/download/v0.13.0/nvim-linux-x86_64.tar.gz
echo "c5729f72f4e1928b5a986237f6b9e0751471724734389c3d6110dab857a805a0  $nvim.tar.gz" | sha256sum -c -
tar -xzf "$nvim.tar.gz" -C "$nvim" --strip-components=1
echo "$nvim/bin" >> "$GITHUB_PATH"
