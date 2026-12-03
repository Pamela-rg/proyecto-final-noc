#!/usr/bin/env bash
set -Eeuo pipefail
TAG=orquestador
source "$(dirname -- "${BASH_SOURCE[0]}")/../lib/comun.sh"

# Se agotan las operaciones seleccionadas aunque alguna falle.
uso() { printf 'Uso: orquestador.sh [-m] [-l] [-r] [-a] [-t] [-h]\n'; }
operacion() {
  local nombre=$1 codigo=0
  printf '%s | %s | inicio\n' "$(date -Iseconds)" "$nombre" >> "$BASE/operaciones.log"
  registro "Inicio: $nombre"
  if [[ -f $BASE/scripts/$nombre && -x $BASE/scripts/$nombre ]]; then
    "$BASE/scripts/$nombre" || codigo=$?
  else
    codigo=1
    registro "Script ausente o no ejecutable: $nombre"
  fi
  printf '%s | %s | fin | código=%s\n' "$(date -Iseconds)" "$nombre" "$codigo" >> "$BASE/operaciones.log"
  registro "Fin: $nombre (código=$codigo)"
  return "$codigo"
}
m=0 l=0 r=0 a=0
while getopts ':mlrath' opcion; do
  case "$opcion" in
    m) m=1 ;;
    l) l=1 ;;
    r) r=1 ;;
    a) a=1 ;;
    t) m=1 l=1 r=1 a=1 ;;
    h) uso; exit 0 ;;
    *) uso >&2; fallar 'Opción inválida' ;;
  esac
done
shift "$((OPTIND-1))"
(( $# == 0 && m+l+r+a > 0 )) || { uso >&2; fallar 'Selecciona una operación'; }
resultado=0
if (( m )); then operacion monitoreo.sh || resultado=1; fi
if (( l )); then operacion analisis_logs.sh || resultado=1; fi
if (( r )); then operacion respaldo_versionado.sh || resultado=1; fi
if (( a )); then operacion auditoria_seguridad.sh || resultado=1; fi
exit "$resultado"
