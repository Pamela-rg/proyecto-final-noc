#!/usr/bin/env bash
set -Eeuo pipefail
source "$(dirname -- "${BASH_SOURCE[0]}")/../lib/comun.sh"
cd "$BASE"
paso() { printf '\n[%s] %s\n' "$(date -Iseconds)" "$*"; }
esperar_fallo() {
  local codigo=0
  "$@" || codigo=$?
  [[ $codigo == 1 ]]
  printf 'Código 1 verificado\n'
}
paso 'Sintaxis y permisos de ejecución'
for script in ./*.sh; do [[ -x $script ]]; bash -n "$script"; done
paso 'Despliegue, puertos y permisos efectivos de SSH'
./desplegar_entorno.sh
motor
transporte
for servicio in servidor-ssh servidor-web servidor-archivos; do
  "$ENGINE" inspect --format '{{.State.Running}}' "$servicio" | grep -Fx true
  "$ENGINE" inspect --format '{{range $red, $v := .NetworkSettings.Networks}}{{$red}}{{end}}' "$servicio" | grep -Fx red-segura
  "$ENGINE" port "$servicio"
done
"$ENGINE" inspect --format '{{range .Mounts}}{{println .Name .Destination}}{{end}}' servidor-ssh |
  awk '$1=="volumen_web" && $2=="/srv/web" {w=1} $1=="volumen_archivos" && $2=="/datos" {a=1} END {exit !(w&&a)}'
"$ENGINE" inspect --format '{{range .Mounts}}{{println .Name .Destination}}{{end}}' servidor-web | grep -Fx 'volumen_web /srv/web'
"$ENGINE" inspect --format '{{range .Mounts}}{{println .Name .Destination}}{{end}}' servidor-archivos | grep -Fx 'volumen_archivos /datos'
for puerto in 2222 2223; do
  codigo=0
  ssh "${SSH_OPTS[@]}" -o PubkeyAuthentication=no -p "$puerto" "$BASTION" true >/dev/null 2>&1 || codigo=$?
  [[ $codigo == 255 ]]
  printf 'SSH sin clave denegado (puerto %s)\n' "$puerto"
done
tmp_sftp=$(mktemp -d "$STATE/prueba-sftp.XXXXXX")
trap 'rm -rf -- "$tmp_sftp"' EXIT
printf 'Documento sintetico de verificacion\n' > "$tmp_sftp/carga.txt"
nombre_sftp=".prueba-${tmp_sftp##*.}.txt"
printf 'put "%s" /datos/%s\nget /datos/%s "%s"\nrm /datos/%s\n' \
  "$tmp_sftp/carga.txt" "$nombre_sftp" "$nombre_sftp" "$tmp_sftp/lectura.txt" "$nombre_sftp" |
  sftp -q -b - -P 2223 "${SSH_OPTS[@]}" "$BASTION" >/dev/null
cmp "$tmp_sftp/carga.txt" "$tmp_sftp/lectura.txt"
rm -rf -- "$tmp_sftp"
trap - EXIT
printf 'SFTP: escritura y lectura idénticas\n'
paso 'Redepliegue y recuperación del portal sin cambio de IDs'
ids() {
  for servicio in servidor-ssh servidor-web servidor-archivos; do
    "$ENGINE" inspect --format '{{.Id}}' "$servicio"
  done
  "$ENGINE" network inspect --format '{{.ID}}' red-segura
}
antes=$(ids)
./desplegar_entorno.sh
[[ $(ids) == "$antes" ]]
"$ENGINE" stop servidor-web >/dev/null
./desplegar_entorno.sh
[[ $(ids) == "$antes" ]]
paso 'Monitoreo y alertas locales'
NOC_DISCO_MAX=0 NOC_MEM_MAX=0 ./monitoreo.sh
grep -F 'Umbral superado: disco' alertas.log | tail -n1
grep -F 'Umbral superado: memoria' alertas.log | tail -n1
paso 'Análisis sintético y análisis vía SCP'
./analisis_logs.sh fixtures/access.txt
r=reportes/reporte_logs_$(date +%F).txt
grep -Fx 'Total: 5' "$r"
grep -Fx 'Errores 4xx/5xx (BRE): 4' "$r"
grep -Fx 'Bytes: 300' "$r"
grep -Fx '192.0.2.10 2' "$r"
grep -Fx '198.51.100.20 /admin 403 40' "$r"
grep -Fx '198.51.100.20' "$r"
for ruta in login login admin ausente; do
  curl -sS -o /dev/null "http://127.0.0.1:8080/$ruta"
done
./analisis_logs.sh
grep -E '^Código (401|403|404): [1-9][0-9]*$' "$r"
paso 'Respaldo repetido, SHA-256 e historial'
./respaldo_versionado.sh
primero=$(git -C respaldos rev-parse HEAD)
./respaldo_versionado.sh
[[ $(git -C respaldos rev-parse HEAD^) == "$primero" ]]
(cd respaldos && sha256sum -c SHA256SUMS)
paso 'Auditoría individual, global y usuario inexistente'
./auditoria_seguridad.sh root
grep -F ',root,' reportes/auditoria_usuarios.csv
esperar_fallo ./auditoria_seguridad.sh noc-inexistente-prueba
# El único cambio de permisos ocurre al crear un archivo sintético desechable.
archivo_demo=$("$ENGINE" exec servidor-archivos mktemp /datos/.noc-prueba-0777.XXXXXX)
limpiar() { "$ENGINE" exec servidor-archivos rm -f -- "$archivo_demo"; }
trap limpiar EXIT
"$ENGINE" exec servidor-archivos chmod 0777 "$archivo_demo"
./auditoria_seguridad.sh
grep -E '^volumen_archivos,[1-9][0-9]*,completa$' reportes/auditoria_permisos.csv
limpiar
trap - EXIT
paso 'Orquestador, rutas exitosas y error controlado'
./orquestador.sh -h
esperar_fallo ./orquestador.sh -z
./orquestador.sh -t
for script in monitoreo analisis_logs respaldo_versionado auditoria_seguridad; do
  grep -F "$script.sh | fin | código=0" operaciones.log | tail -n1
done
awk -F ' \\| ' 'NF != 3 {exit 1} END {if (!NR) exit 1}' auditoria.log
paso 'Todas las comprobaciones de este entorno pasaron'
