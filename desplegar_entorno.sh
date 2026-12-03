#!/usr/bin/env bash
set -Eeuo pipefail
TAG=despliegue_noc
source "$(dirname -- "${BASH_SOURCE[0]}")/lib/comun.sh"

# Solo se adoptan recursos marcados por este proyecto.
label=org.proyecto.noc
exec 9>"$STATE/despliegue.lock"
flock 9
registro 'Inicio del despliegue'
motor
registro "Motor operativo: $ENGINE"
recurso() {
  local tipo=$1 nombre=$2 propietario
  if "$ENGINE" "$tipo" inspect "$nombre" >/dev/null 2>&1; then
    propietario=$("$ENGINE" "$tipo" inspect --format "{{index .Labels \"$label\"}}" "$nombre")
    [[ $propietario == proyecto-final-noc ]] || fallar "Recurso ajeno: $tipo $nombre"
  else
    "$ENGINE" "$tipo" create --label "$label=proyecto-final-noc" "$nombre" >/dev/null
  fi
  registro "$tipo $nombre verificado"
}
contenedor() {
  local nombre=$1 propietario
  shift
  if "$ENGINE" container inspect "$nombre" >/dev/null 2>&1; then
    propietario=$("$ENGINE" container inspect --format "{{index .Config.Labels \"$label\"}}" "$nombre")
    [[ $propietario == proyecto-final-noc ]] || fallar "Contenedor ajeno: $nombre"
    if [[ $("$ENGINE" container inspect --format '{{.State.Running}}' "$nombre") != true ]]; then
      "$ENGINE" start "$nombre" >/dev/null
    fi
  else
    "$ENGINE" run -d --name "$nombre" --hostname "$nombre" --network red-segura \
      --label "$label=proyecto-final-noc" "$@" >/dev/null
  fi
  registro "$nombre iniciado"
}
recurso network red-segura
recurso volume volumen_web
recurso volume volumen_archivos
recurso volume noc_hostkeys_archivos
mkdir -p "$STATE/montajes"
if [[ ! -e $STATE/id_ed25519 ]]; then
  ssh-keygen -q -t ed25519 -N '' -C noc-laboratorio -f "$STATE/id_ed25519"
fi
ssh-keygen -y -f "$STATE/id_ed25519" > "$STATE/montajes/authorized_keys"
chmod 644 "$STATE/montajes/authorized_keys"
install -m 644 "$BASE/infra/nginx.conf" "$STATE/montajes/nginx.conf"
registro 'Clave pública y configuración de laboratorio preparadas'
archivo_imagen=localhost/proyecto-final-noc-archivos:1
if ! "$ENGINE" image inspect "$archivo_imagen" >/dev/null 2>&1; then
  "$ENGINE" build -q -t "$archivo_imagen" -f "$BASE/infra/Containerfile" "$BASE/infra" >/dev/null
fi
"$ENGINE" run --rm --network none --label "$label=proyecto-final-noc" \
  -v volumen_web:/srv/web -v volumen_archivos:/datos --entrypoint /bin/sh "$archivo_imagen" -ec '
    umask 022
    mkdir -p /srv/web/public /srv/web/logs
    set -C
    [ -e /srv/web/public/index.html ] || printf "%s\n" "Portal NOC de laboratorio" > /srv/web/public/index.html
    [ -e /srv/web/logs/access.log ] || touch /srv/web/logs/access.log
    [ -e /datos/bienvenida.txt ] || printf "%s\n" "Documento sintetico NOC" > /datos/bienvenida.txt'
contenedor servidor-ssh -p 127.0.0.1:2222:2222 \
  -e USER_NAME=noc -e PASSWORD_ACCESS=false -e SUDO_ACCESS=false \
  -e PUBLIC_KEY_FILE=/entrada/authorized_keys \
  -v "$STATE/montajes:/entrada:ro,z" -v volumen_web:/srv/web:ro -v volumen_archivos:/datos:ro \
  lscr.io/linuxserver/openssh-server:latest
contenedor servidor-web -p 127.0.0.1:8080:80 \
  -v volumen_web:/srv/web -v "$STATE/montajes/nginx.conf:/etc/nginx/conf.d/default.conf:ro,z" \
  docker.io/library/nginx:alpine
contenedor servidor-archivos -p 127.0.0.1:2223:22 \
  -v volumen_archivos:/datos -v noc_hostkeys_archivos:/hostkeys \
  -v "$STATE/montajes/authorized_keys:/etc/noc/authorized_keys:ro,z" "$archivo_imagen"

# Las claves de host se obtienen directamente de los contenedores propios.
tmp=$(mktemp "$STATE/known_hosts.XXXXXX")
trap 'rm -f -- "$tmp"' EXIT
for nombre in servidor-ssh servidor-archivos; do
  puerto=2222; directorio=/config
  if [[ $nombre == servidor-archivos ]]; then puerto=2223; directorio=/hostkeys; fi
  clave=
  for _ in {1..30}; do
    if clave=$("$ENGINE" exec "$nombre" sh -c 'find "$1" -name ssh_host_ed25519_key.pub -exec cat {} \;' sh "$directorio" 2>/dev/null) &&
       [[ $clave == ssh-ed25519\ * ]]; then break; fi
    sleep 1
  done
  [[ $clave == ssh-ed25519\ * ]] || fallar "Clave de host no disponible: $nombre"
  printf '[127.0.0.1]:%s %s\n' "$puerto" "$clave" >> "$tmp"
done
if [[ -e $STATE/known_hosts ]]; then
  cmp -s "$tmp" "$STATE/known_hosts" || fallar 'Cambió la identidad SSH de un servicio'
else
  cp "$tmp" "$STATE/known_hosts"
fi
transporte
# La imagen instala primero la clave. ssh-copy-id comprueba que ya tiene acceso.
ssh-copy-id -i "$STATE/id_ed25519.pub" -p 2222 "${SSH_OPTS[@]}" "$BASTION" >/dev/null
ssh "${SSH_OPTS[@]}" -p 2222 "$BASTION" 'test -r /srv/web/logs/access.log && test -r /datos/bienvenida.txt'
printf 'ls /datos/bienvenida.txt\n' | sftp -q -b - -P 2223 "${SSH_OPTS[@]}" "$BASTION" >/dev/null
curl -fsS --retry 5 --retry-connrefused http://127.0.0.1:8080/ | grep -Fx 'Portal NOC de laboratorio'
registro 'Servicios HTTP, SSH y SFTP verificados'
