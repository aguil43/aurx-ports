# Configurar GitHub para publicar

Una sola vez, por el dueño del repositorio y **antes de que `publicar.yml` llegue a `main`**: si el entorno no
existe, GitHub lo crea sin aprobación ni límite de ramas.

## 1. Entorno `publicar`: aprobación manual y solo desde `main`

```sh
repo=aguil43/aurx-ports
gh api -X PUT "repos/$repo/environments/publicar" --input - <<JSON
{ "reviewers": [{ "type": "User", "id": $(gh api user --jq .id) }],
  "deployment_branch_policy": { "protected_branches": false, "custom_branch_policies": true } }
JSON
gh api -X POST "repos/$repo/environments/publicar/deployment-branch-policies" -f name=main
```

## 2. Secretos de ese entorno

El segundo comando pide la contraseña sin mostrarla.

```sh
gh secret set AURX_LLAVE --env publicar --repo "$repo" < ~/.ssh/aurx-ci.key.pem
gh secret set AURX_CLAVE --env publicar --repo "$repo"
```

Van en el entorno, no en el repositorio: así solo los ve el trabajo que firma, y tras la aprobación.

## 3. Pages

Con la rama `main` ya subida:

```sh
gh api -X POST "repos/$repo/pages" -f build_type=workflow
```

## 4. Primera publicación

```sh
gh workflow run publicar.yml --repo "$repo" --ref main -f primera=true
```

Aprobarla en la pestaña **Actions**. Las siguientes empiezan solas con cada cambio en `main` y también esperan la
aprobación. Antes de aprobar, revisar qué cambió en `ports/`, `tools/` y `.github/`.

## Si algo va mal

- **Falló el despliegue, pero `publicado` está al día:** lanzar el flujo a mano sin `primera`; vuelve a desplegar.
- **Falta la rama `publicado`:** no usar `primera`, que reiniciaría el `serial`. Recuperar la rama con
  `git push origin <commit>:refs/heads/publicado`.
- **La llave se filtró:** borrar los secretos, quitar la llave de `TrustedKeys.kt` en Terxminator y publicar una
  versión con otra. Las versiones ya instaladas seguirán confiando en la antigua hasta actualizarse.
