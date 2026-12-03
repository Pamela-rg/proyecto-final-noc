#!/usr/bin/env bash
set -Eeuo pipefail
TAG=auditoria_seguridad
source "$(dirname -- "${BASH_SOURCE[0]}")/../lib/comun.sh"

# Las cuentas se consultan por nombre. Los reportes usan ordinales de esta
# ejecución y omiten nombres, rutas, UID exactos y pertenencias de grupo.
(( $# <= 1 )) || fallar 'Uso: auditoria_seguridad.sh [usuario]'
registro 'Inicio de auditoría de cuentas y permisos'
tmp=$(mktemp -d "$STATE/cuentas.XXXXXX")
trap 'rm -rf -- "$tmp"' EXIT
getent passwd > "$tmp/padron"
if (( $# )); then
  getent passwd -- "$1" > "$tmp/seleccion" || fallar 'Usuario inexistente'
else
  cp "$tmp/padron" "$tmp/seleccion"
fi
uid_min=$(awk '$1=="UID_MIN" {print $2; exit}' /etc/login.defs)
uid_min=${uid_min:-1000}
n=0
: > "$tmp/cuentas"
while IFS=: read -r usuario _ uid _ _ home shell; do
  n=$((n+1))
  if [[ $(id -u -- "$usuario" 2>/dev/null) != "$uid" ]]; then
    printf '%s,%s,%s\n' "$n" indeterminada no_resuelta >> "$tmp/cuentas"
    continue
  fi
  clase=regular
  case "$uid" in
    0) clase=root ;;
    *) if (( uid < uid_min || uid == 65534 )); then clase=sistema; fi ;;
  esac
  hallazgos=()
  [[ -d $home ]] || hallazgos+=(home_inexistente)
  grep -Fxq -- "$shell" /etc/shells || hallazgos+=(shell_no_estandar)
  coincidencias=$(awk -F: -v uid="$uid" '$3==uid {n++} END {print n+0}' "$tmp/padron")
  (( coincidencias <= 1 )) || hallazgos+=(uid_duplicado)
  read -ra grupos <<< "$(id -G -- "$usuario")"
  (( ${#grupos[@]} > 1 )) || hallazgos+=(grupos_secundarios_vacios)
  estado=$(IFS=';'; printf '%s' "${hallazgos[*]:-sin_hallazgos}")
  printf '%s,%s,%s\n' "$n" "$clase" "$estado" >> "$tmp/cuentas"
done < "$tmp/seleccion"
awk 'BEGIN {print "cuenta,clase,hallazgos"} {print}' "$tmp/cuentas" > "$REPORT/auditoria_usuarios.csv"
estado_home=completa
# Los diagnósticos se cuentan en memoria y nunca se guardan rutas personales.
if ! inaccesibles=$({ find /home -xdev -type f -perm 0777 -printf . 2>&1 >&3; } \
    3>"$tmp/marcas" | awk '/Permission denied$/ {n++} END {print n+0}'); then
  estado_home=parcial
fi
cantidad_home=$(wc -c < "$tmp/marcas")
estado_vol=no_disponible
cantidad_vol=NA
if (motor) >/dev/null 2>&1; then
  motor
  if cantidad_vol=$("$ENGINE" exec servidor-ssh sh -ec '
    marcas=$(find /datos -type f -perm 0777 -exec printf . \;)
    printf "%s\n" "${#marcas}"
  ' 2>/dev/null); then
    estado_vol=completa
  fi
fi
printf 'ambito,archivos_0777,cobertura\n/home,%s,%s\nvolumen_archivos,%s,%s\n' \
  "$cantidad_home" "$estado_home" "$cantidad_vol" "$estado_vol" > "$REPORT/auditoria_permisos.csv"
printf 'Cuentas auditadas: %s\n/home 0777: %s (%s)\nAccesos denegados en /home: %s\nVolumen 0777: %s (%s)\n' \
  "$n" "$cantidad_home" "$estado_home" "$inaccesibles" "$cantidad_vol" "$estado_vol" > "$REPORT/auditoria.txt"
registro "Auditoría registrada: cuentas=$n; /home=$estado_home; volumen=$estado_vol"
[[ $estado_vol == completa ]] || fallar 'Auditoría del volumen pendiente'
