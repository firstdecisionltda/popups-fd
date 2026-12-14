#!/usr/bin/env bash
# Baixa a arte (ou usa uma imagem já publicada), atualiza o manifest e envia num commit só.
# Se alguém publicar no meio (ex.: Farol), refaz tudo em cima do main novo.
set -euo pipefail
PY="${PY:-python3}"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
BASE="${BASE_ENTRADA:-https://raw.githubusercontent.com/firstdecisionltda/wallpaper-entrada}"
aqui="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cp "$aqui/publicar_wallpaper.py" "$TMP/publicar.py"   # o reset abaixo não troca o script em uso

if [[ -n "${IMAGEM_EXISTENTE:-}" ]]; then
  args=(--existente "$IMAGEM_EXISTENTE")
else
  [[ "${ARQUIVO:-}" =~ ^entrada/[A-Za-z0-9_-]+\.(jpg|jpeg|png)$ ]] || { echo "::error::caminho de entrada inválido"; exit 1; }
  [[ "${COMMIT:-}" =~ ^[0-9a-f]{40}$ ]] || { echo "::error::commit de entrada inválido"; exit 1; }
  curl -fsS --retry 5 --retry-all-errors --retry-delay 5 --max-time 60 --max-filesize 15728640 \
    -o "$TMP/arte" "$BASE/$COMMIT/$ARQUIVO" ||
    { echo "::error title=Wallpaper recusado::não consegui baixar a arte, ou ela passa de 15 MB"; exit 1; }
  args=(--imagem "$TMP/arte")
fi

for tentativa in 1 2 3 4 5; do
  git fetch -q origin main
  git reset -q --hard origin/main
  "$PY" "$TMP/publicar.py" --repo . "${args[@]}"
  git add manifest.json images
  git diff --cached --quiet && exit 0
  versao="$("$PY" -c 'import json;print(json.load(open("manifest.json",encoding="utf-8"))["version"])')"
  git commit -q -m "Wallpaper: manifest $versao"
  if git push -q origin HEAD:main; then echo "Publicado."; exit 0; fi
  echo "O main andou durante a publicação; refazendo (tentativa $tentativa)."
  sleep "${ESPERA:-5}"
done
echo "::error::não consegui publicar depois de 5 tentativas"
exit 1
