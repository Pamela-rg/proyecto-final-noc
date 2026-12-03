# Biblioteca de logging, transporte e infraestructura. Se carga desde cada script.
umask 077
export LC_ALL=C
BASE=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)
STATE=$BASE/.estado
REPORT=$BASE/reportes
TAG=${TAG:-${0##*/}}
mkdir -p "$STATE" "$REPORT"
registro() {
  local mensaje=$*
  printf '%s | %s | %s\n' "$(date -Iseconds)" "${0##*/}" "$mensaje" >> "$BASE/auditoria.log"
  logger -t "$TAG" -- "$mensaje" || :
}
manejar_error() {
  registro "Error en línea $2, código original $1"
  printf 'Error en %s, línea %s, código original %s\n' "${0##*/}" "$2" "$1" >&2
  exit 1
}
trap 'manejar_error "$?" "$LINENO"' ERR
fallar() {
  registro "$*"
  printf '%s\n' "$*" >&2
  return 1
}
motor() {
  local candidato
  for candidato in ${NOC_ENGINE:-podman docker}; do
    if [[ $candidato == docker || $candidato == podman ]] &&
      command -v "$candidato" >/dev/null && "$candidato" info >/dev/null 2>&1; then
      ENGINE=$candidato
      return
    fi
  done
  fallar 'Docker o Podman operativo requerido'
}
transporte() {
  SSH_OPTS=(-o IdentityFile="$STATE/id_operacion" -o IdentitiesOnly=yes -o IdentityAgent=none
    -o BatchMode=yes -o StrictHostKeyChecking=yes -o UserKnownHostsFile="$STATE/known_hosts"
    -o GlobalKnownHostsFile=/dev/null -o ConnectTimeout=5 -o LogLevel=ERROR)
  BASTION=noc@127.0.0.1
}
