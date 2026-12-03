#!/usr/bin/env bash
set -Eeuo pipefail
source "$(dirname -- "${BASH_SOURCE[0]}")/../lib/comun.sh"

# El Bastion toma una copia estable y calcula su huella antes de SCP.
exec 9>"$STATE/respaldo.lock"
flock 9
transporte
tmp=$(mktemp -d "$STATE/respaldo.XXXXXX")
remoto=
limpiar() {
  if [[ -n $remoto ]]; then
    ssh "${SSH_OPTS[@]}" -p 2222 "$BASTION" "rm -rf -- '$remoto'" >/dev/null 2>&1 ||
      registro 'No se pudo retirar el temporal del Bastion'
  fi
  rm -rf -- "$tmp"
}
trap limpiar EXIT
registro 'Inicio de respaldo por SSH'
remoto=$(ssh "${SSH_OPTS[@]}" -p 2222 "$BASTION" 'mktemp -d /tmp/noc-respaldo.XXXXXX')
[[ $remoto =~ ^/tmp/noc-respaldo\.[A-Za-z0-9]+$ ]] || { remoto=; fallar 'Ruta temporal inesperada'; }
ssh "${SSH_OPTS[@]}" -p 2222 "$BASTION" "cd '$remoto' && cp /srv/web/logs/access.log . &&
  cp /entrada/nginx.conf . && sha256sum access.log nginx.conf > SHA256SUMS"
scp -q -P 2222 "${SSH_OPTS[@]}" \
  "$BASTION:$remoto/access.log" "$BASTION:$remoto/nginx.conf" "$BASTION:$remoto/SHA256SUMS" "$tmp/"
(cd "$tmp" && sha256sum -c SHA256SUMS)
registro 'Integridad SHA-256 del respaldo verificada'
repo=$BASE/respaldos
mkdir -p "$repo"
if [[ ! -e $repo/.git ]]; then
  git init -q -b main "$repo"
  git -C "$repo" config user.name 'Proyecto NOC'
  git -C "$repo" config user.email 'noc@users.noreply.github.com'
fi
[[ -z $(git -C "$repo" status --porcelain) ]] || fallar 'El repositorio de respaldos tiene cambios pendientes'
for archivo in access.log nginx.conf SHA256SUMS; do
  mv -- "$tmp/$archivo" "$repo/$archivo"
done
git -C "$repo" add -- access.log nginx.conf SHA256SUMS
git -C "$repo" diff --cached --check
git -C "$repo" commit -q --allow-empty -m "Respaldo verificado $(date -Iseconds)"
registro "Respaldo registrado en Git: $(git -C "$repo" rev-parse --short HEAD)"
