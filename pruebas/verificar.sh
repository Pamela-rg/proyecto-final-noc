#!/usr/bin/env bash
set -Eeuo pipefail
source "$(dirname -- "${BASH_SOURCE[0]}")/../lib/comun.sh"
cd "$BASE"
paso() { printf '\n[%s] %s\n' "$(date -Iseconds)" "$*"; }
esperar_fallo() {
  local codigo=0
  "$@" || codigo=$?
  [[ $codigo == 1 ]] || { printf 'Se esperaba código 1 y se obtuvo %s\n' "$codigo" >&2; return 1; }
  printf 'Código 1 verificado\n'
}
paso 'Sintaxis y permisos de ejecución'
for script in ./scripts/*.sh; do [[ -x $script ]]; bash -n "$script"; done
paso 'Despliegue, puertos y permisos efectivos de SSH'
./scripts/desplegar_entorno.sh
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
config_inode=$(stat -c %i "$STATE/montajes/nginx.conf")
./scripts/desplegar_entorno.sh
[[ $(ids) == "$antes" ]]
[[ $(stat -c %i "$STATE/montajes/nginx.conf") == "$config_inode" ]]
ssh "${SSH_OPTS[@]}" -p 2222 "$BASTION" 'test -r /entrada/nginx.conf'
printf 'Segundo despliegue: IDs e inode conservados, configuración legible por Bastion\n'
"$ENGINE" stop servidor-web >/dev/null
./scripts/desplegar_entorno.sh
[[ $(ids) == "$antes" ]]
paso 'Monitoreo, umbrales normales y alertas locales'
cantidad_alertas() {
  if [[ -e alertas.log ]]; then wc -l < alertas.log; else printf '0\n'; fi
}
anteriores=$(cantidad_alertas)
NOC_DISCO_MAX=100 NOC_MEM_MAX=100 NOC_CARGA_MAX=999999 ./scripts/monitoreo.sh
[[ $(cantidad_alertas) == "$anteriores" ]]
[[ -s reportes/monitoreo.txt && -s reportes/monitoreo.csv ]]
grep -E '^fecha,|^Fecha,' reportes/monitoreo.csv
printf 'Umbrales normales: TXT y CSV generados sin alertas nuevas\n'
printf 'Prueba controlada: umbrales de disco y memoria fijados en 0 %%\n'
NOC_DISCO_MAX=0 NOC_MEM_MAX=0 ./scripts/monitoreo.sh
grep -F 'Umbral superado: disco' alertas.log | tail -n1
grep -F 'Umbral superado: memoria' alertas.log | tail -n1
paso 'Análisis sintético y análisis vía SCP'
./scripts/analisis_logs.sh fixtures/access.txt
r=reportes/reporte_logs_$(date +%F).txt
resumen_http() {
  grep -E '^(Origen:|SHA-256 de entrada:|Total:|Código [0-9]{3}:)' "$r"
  awk '/^Total: / {total=$2; encontrados++} /^Código [0-9]+: / {cuenta+=$3}
       END {exit !(encontrados==1 && cuenta==total)}' "$r"
}
resumen_http
grep -Fxq 'Total: 5' "$r"
grep -Fx 'Errores 4xx/5xx (BRE): 4' "$r"
grep -Fx 'Bytes: 300' "$r"
grep -Fx '192.0.2.10 2' "$r"
grep -Fx '198.51.100.20 /admin 403 40' "$r"
grep -Fx '198.51.100.20' "$r"
ranking=$(mktemp "$STATE/ranking.XXXXXX")
trap 'rm -f -- "$ranking"' EXIT
for n in {1..6}; do
  for ((i=0; i<7-n; i++)); do
    printf '192.0.2.%s - - [02/Dec/2026:19:00:00 +0000] "GET /ruta%s HTTP/1.1" 200 10 "-" "NOC"\n' "$n" "$n"
  done
done > "$ranking"
./scripts/analisis_logs.sh "$ranking"
resumen_http
grep -Fxq 'Total: 21' "$r"
grep -Fx 'Código 200: 21' "$r"
grep -Fx 'Bytes: 210' "$r"
for seccion in IPs rutas; do
  prefijo=192.0.2.
  [[ $seccion != rutas ]] || prefijo=/ruta
  esperado=$(for n in {1..5}; do printf '%s %s%s\n' "$((7-n))" "$prefijo" "$n"; done)
  [[ $(awk -v inicio="Top 5 $seccion" '$0==inicio {p=1;next} p && NF==0 {exit} p{print}' "$r") == "$esperado" ]]
  printf 'Top 5 %s ordenado y truncado\n' "$seccion"
done
rm -f -- "$ranking"
trap - EXIT
for ruta in login login admin ausente; do
  curl -sS -o /dev/null "http://127.0.0.1:8080/$ruta"
done
./scripts/analisis_logs.sh
resumen_http
for codigo in 401 403 404; do
  grep -E "^Código $codigo: [1-9][0-9]*$" "$r"
done
paso 'Respaldo repetido, SHA-256 e historial'
./scripts/respaldo_versionado.sh
primero=$(git -C respaldos rev-parse HEAD)
./scripts/respaldo_versionado.sh
[[ $(git -C respaldos rev-parse HEAD^) == "$primero" ]]
printf 'SHA-256 de la instantánea en Bastion:\n'
cat respaldos/SHA256SUMS
printf 'SHA-256 calculado en destino:\n'
(cd respaldos && sha256sum access.log nginx.conf && sha256sum -c SHA256SUMS)
restauracion=$(mktemp -d "$STATE/prueba-restauracion.XXXXXX")
trap 'rm -rf -- "$restauracion"' EXIT
git clone -q --no-local respaldos "$restauracion/copia"
(cd "$restauracion/copia" && sha256sum -c SHA256SUMS && git fsck --no-dangling)
rm -rf -- "$restauracion"
trap - EXIT
printf 'Restauración temporal e integridad Git verificadas\n'
paso 'Auditoría individual, global y usuario inexistente'
./scripts/auditoria_seguridad.sh root
grep -F ',root,' reportes/auditoria_usuarios.csv
esperar_fallo ./scripts/auditoria_seguridad.sh noc-inexistente-prueba
# El único cambio de permisos ocurre al crear un archivo sintético desechable.
archivo_demo=$("$ENGINE" exec servidor-archivos mktemp /datos/.noc-prueba-0777.XXXXXX)
limpiar() { "$ENGINE" exec servidor-archivos rm -f -- "$archivo_demo"; }
trap limpiar EXIT
"$ENGINE" exec servidor-archivos chmod 0777 "$archivo_demo"
./scripts/auditoria_seguridad.sh
grep -E '^volumen_archivos,[1-9][0-9]*,completa$' reportes/auditoria_permisos.csv
grep -E '^/home 0777:|^Accesos denegados en /home:' reportes/auditoria.txt
limpiar
trap - EXIT
cuentas=$(mktemp -d "$STATE/prueba-cuentas.XXXXXX")
trap 'rm -rf -- "$cuentas"' EXIT
cat > "$cuentas/getent" <<'MOCK'
#!/usr/bin/env bash
case "$*" in
  passwd|'passwd -- noc-sintetico')
    printf '%s\n' 'noc-sintetico:x:61000:61000::/nonexistent/noc-fixture:/bin/noc-shell'
    [[ $# != 1 ]] || printf '%s\n' 'noc-duplicado:x:61000:61000::/nonexistent:/bin/sh'
    ;;
  *) exec /usr/bin/getent "$@" ;;
esac
MOCK
cat > "$cuentas/id" <<'MOCK'
#!/usr/bin/env bash
case "$*" in
  '-u -- noc-sintetico'|'-G -- noc-sintetico') echo 61000 ;;
  *) exec /usr/bin/id "$@" ;;
esac
MOCK
chmod +x "$cuentas/getent" "$cuentas/id"
PATH="$cuentas:$PATH" ./scripts/auditoria_seguridad.sh noc-sintetico
grep -Fx '1,regular,home_inexistente;shell_no_estandar;uid_duplicado;grupos_secundarios_vacios' reportes/auditoria_usuarios.csv
rm -rf -- "$cuentas"
trap - EXIT
paso 'Orquestador, rutas exitosas y error controlado'
./scripts/orquestador.sh -h
esperar_fallo ./scripts/orquestador.sh -z
for opcion in m l r a; do
  ./scripts/orquestador.sh "-$opcion"
  printf 'Opción -%s ejecutada con código 0\n' "$opcion"
done
esperar_fallo env NOC_DISCO_MAX=invalido ./scripts/orquestador.sh -m -l
tail -4 operaciones.log | grep -F 'monitoreo.sh | fin | código=1'
tail -2 operaciones.log | grep -F 'analisis_logs.sh | fin | código=0'
./scripts/orquestador.sh -t
for script in monitoreo analisis_logs respaldo_versionado auditoria_seguridad; do
  grep -F "$script.sh | fin | código=0" operaciones.log | tail -n1
done
awk -F ' \\| ' 'NF != 3 {exit 1} END {if (!NR) exit 1}' auditoria.log
paso 'Todas las comprobaciones de este entorno pasaron'
