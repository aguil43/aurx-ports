# Con los programas de «construir.sh --pc»: ninguno tiene permiso de ejecución, como en la tablet.
fallo() { echo "$*" >&2; exit 1; }
prueba() { # descripción orden...
    que=$1
    shift
    salida=$("$@" 2>&1) || fallo "$que: $salida"
}
contiene() { # archivo texto
    grep -q -F -e "$2" "$1" || fallo "$1 no contiene $2: $(cat "$1")"
}

prueba versión git --version
[ "$(git --exec-path)" = "$HOME/.local/share/git/libexec/git-core" ] || fallo "exec-path: $(git --exec-path)"
export EDITOR=true
git config --global user.name Prueba
git config --global user.email prueba@example.org
git config --global init.defaultBranch main
git config --global protocol.file.allow always

prueba init git init a
cd a || exit 1
[ -f .git/info/exclude ] || fallo "faltan las plantillas"
echo uno > f
git add f
prueba commit git commit -m uno
for rama in x y; do
    git switch -q -c $rama main
    echo $rama > $rama
    git add $rama
    git commit -q -m $rama
done
git switch -q main
prueba "merge de tres" git merge x y -m pulpo
prueba paginador git -c core.pager=cat -p log

prueba "clone file://" git clone "file://$HOME/a" "$HOME/b"
prueba "clone --no-local" git clone --no-local --bare "$HOME/a" "$HOME/r.git"
git remote add origin "$HOME/r.git"
echo dos >> f
git commit -q -a -m dos
prueba push git push -u origin main
prueba pull git pull
git -C "$HOME/r.git" log -1 --format=%s main > "$TMPDIR/ultimo"
contiene "$TMPDIR/ultimo" dos

git switch -q x
prueba rebase git rebase main
git switch -q main
echo tres >> f
prueba stash git stash
prueba "stash pop" git stash pop
git checkout -q f

printf '#!/bin/sh\necho gancho > "%s/gancho"\n' "$HOME" > .git/hooks/pre-commit 2>/dev/null ||
    { mkdir .git/hooks && printf '#!/bin/sh\necho gancho > "%s/gancho"\n' "$HOME" > .git/hooks/pre-commit; }
chmod 755 .git/hooks/pre-commit
prueba "commit con gancho" git commit --allow-empty -m g
[ -f "$HOME/gancho" ] || fallo "el gancho no se ejecutó"

prueba submodule git submodule add "file://$HOME/r.git" sub
git commit -q -m sub
git clone -q "file://$HOME/a" "$HOME/c"
prueba "submodule update" git -C "$HOME/c" submodule update --init
[ -f "$HOME/c/sub/f" ] || fallo "el submódulo está vacío"

# Un conflicto, resuelto por una herramienta propia.
git switch -q -c z main~1
echo zeta > f
git commit -q -a -m z
git switch -q main
echo eme > f
git commit -q -a -m m
git merge z > /dev/null 2>&1 && fallo "no hubo conflicto"
git config mergetool.mia.cmd 'cat "$REMOTE" > "$MERGED"'
git config mergetool.mia.trustExitCode true
prueba mergetool git mergetool --no-prompt --tool=mia f
contiene f zeta
git commit -q -a -m resuelto

prueba gc git gc
prueba fsck git fsck
prueba alias git -c alias.hola='!echo hola' hola
prueba worktree git worktree add ../w
printf 'protocol=https\nhost=h.example\nusername=u\npassword=p\n\n' | git -c credential.helper=store credential approve
contiene "$HOME/.git-credentials" 'https://u:p@h.example'
# Llega a intentar la conexión: el programa de HTTPS se abre.
for esquema in https http; do
    salida=$(git ls-remote $esquema://127.0.0.1:1/x 2>&1) && fallo "$esquema: conectó"
    case $salida in
    *"unable to access"*) ;;
    *) fallo "$esquema: $salida" ;;
    esac
done
exit 0
