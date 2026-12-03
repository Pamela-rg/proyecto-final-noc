#!/usr/bin/env bash
set -Eeuo pipefail
TAG=despliegue_noc
source "$(dirname -- "${BASH_SOURCE[0]}")/../lib/comun.sh"

# Solo se adoptan recursos marcados por este proyecto.
label=org.proyecto.noc
# --close evita que los procesos persistentes del motor hereden el candado.
if [[ ${NOC_BAJO_CANDADO:-} != 1 ]]; then
  exec flock --close "$STATE/motor.lock" env NOC_BAJO_CANDADO=1 "$BASE/scripts/desplegar_entorno.sh" "$@"
fi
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
chmod 755 "$STATE/montajes"
# Una clave temporal permite que ssh-copy-id instale la identidad operativa
# sin activar contraseñas. El marcador se escribe tras retirar la temporal.
if [[ ! -e $STATE/id_operacion ]]; then
  ssh-keygen -q -t ed25519 -N '' -C noc-operacion -f "$STATE/id_operacion"
fi
if [[ -e $STATE/clave-instalada ]]; then
  ssh-keygen -y -f "$STATE/id_operacion" > "$STATE/montajes/authorized_keys"
else
  if [[ ! -e $STATE/id_ed25519 ]]; then
    ssh-keygen -q -t ed25519 -N '' -C noc-inicial -f "$STATE/id_ed25519"
  fi
  ssh-keygen -y -f "$STATE/id_ed25519" > "$STATE/montajes/authorized_keys"
fi
chmod 644 "$STATE/montajes/authorized_keys"
config_nginx=$STATE/montajes/nginx.conf
if [[ ! -e $config_nginx ]]; then
  install -m 644 "$BASE/infra/nginx.conf" "$config_nginx"
elif ! cmp -s "$BASE/infra/nginx.conf" "$config_nginx"; then
  # Nginx tiene montado el archivo por inode. Conservarlo mantiene el montaje y su etiqueta.
  cat "$BASE/infra/nginx.conf" > "$config_nginx"
fi
# Recuperar instalaciones previas que reemplazaron el archivo dentro del montaje compartido.
if command -v getenforce >/dev/null && [[ $(getenforce) != Disabled ]] &&
  [[ $(stat -c %C "$STATE/montajes") == *:container_file_t:* ]] &&
  [[ $(stat -c %C "$config_nginx") != *:container_file_t:* ]]; then
  chcon --reference="$STATE/montajes" "$config_nginx"
fi
registro 'Clave pública y configuración de laboratorio preparadas'
archivo_imagen=localhost/proyecto-final-noc-archivos:1
if ! "$ENGINE" image inspect "$archivo_imagen" >/dev/null 2>&1; then
  "$ENGINE" build -q -t "$archivo_imagen" -f "$BASE/infra/Containerfile" "$BASE/infra" >/dev/null
fi
"$ENGINE" run --rm --network none --label "$label=proyecto-final-noc" \
  -v volumen_web:/srv/web -v volumen_archivos:/datos --entrypoint /bin/sh "$archivo_imagen" -ec '
    umask 022
    mkdir -p /srv/web/public /srv/web/logs
    chown noc:noc /datos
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
# La imagen desactiva la contraseña. Se exige además publickey como
# único método, incluso en variantes que anuncian keyboard-interactive.
ajuste=$("$ENGINE" exec servidor-ssh sh -ec '
  config=/config/sshd/sshd_config
  servidor=$(command -v sshd || command -v sshd.pam || true)
  [ -n "$servidor" ] || servidor=/usr/sbin/sshd.pam
  if "$servidor" -T -f "$config" | grep -Fxq "authenticationmethods publickey"; then
    exit 0
  fi
  [ -e "$config.noc-original" ] || cp -p "$config" "$config.noc-original"
  { printf "AuthenticationMethods publickey\nKbdInteractiveAuthentication no\n"; cat "$config"; } > "$config.noc-tmp"
  "$servidor" -t -f "$config.noc-tmp"
  cat "$config.noc-tmp" > "$config"
  rm "$config.noc-tmp"
  printf "reiniciar\n"
')
if [[ $ajuste == reiniciar ]]; then
  "$ENGINE" restart servidor-ssh >/dev/null
fi
transporte
# Espera el socket de escucha sin generar intentos de contraseña.
for _ in {1..20}; do
  if ssh-keyscan -T 1 -t ed25519 -p 2222 127.0.0.1 >/dev/null 2>&1; then break; fi
  sleep 1
done
if [[ ! -e $STATE/clave-instalada ]]; then
  if ! ssh "${SSH_OPTS[@]}" -p 2222 "$BASTION" true >/dev/null 2>&1; then
    SSH_INICIAL=(-o IdentityFile="$STATE/id_ed25519" "${SSH_OPTS[@]:2}")
    ssh-copy-id -f -i "$STATE/id_operacion.pub" -p 2222 "${SSH_INICIAL[@]}" "$BASTION" \
      >/dev/null 2>&1 || fallar 'ssh-copy-id no pudo instalar la identidad operativa'
    ssh "${SSH_OPTS[@]}" -p 2222 "$BASTION" true
  fi
  ssh-keygen -y -f "$STATE/id_operacion" > "$STATE/montajes/authorized_keys"
  clave_temporal=$(awk '{print $2}' "$STATE/id_ed25519.pub")
  ssh "${SSH_OPTS[@]}" -p 2222 "$BASTION" "sh -s -- '$clave_temporal'" <<'REVOCAR'
set -eu
umask 077
cd "$HOME/.ssh"
awk -v temporal="$1" '$2 != temporal' authorized_keys > authorized_keys.noc
mv authorized_keys.noc authorized_keys
REVOCAR
  : > "$STATE/clave-instalada"
  rm -f -- "$STATE/id_ed25519" "$STATE/id_ed25519.pub"
  registro 'Identidad operativa copiada con ssh-copy-id; clave inicial retirada'
fi
ssh "${SSH_OPTS[@]}" -p 2222 "$BASTION" 'test -r /srv/web/logs/access.log && test -r /datos/bienvenida.txt'
printf 'ls /datos/bienvenida.txt\n' | sftp -q -b - -P 2223 "${SSH_OPTS[@]}" "$BASTION" >/dev/null
curl -fsS --retry 5 --retry-connrefused http://127.0.0.1:8080/ | grep -Fx 'Portal NOC de laboratorio'
registro 'Servicios HTTP, SSH y SFTP verificados'
