#!/usr/bin/env bash
set -Eeuo pipefail
TAG=monitoreo
source "$(dirname -- "${BASH_SOURCE[0]}")/../lib/comun.sh"

# Métrica agregada del host. No se guardan usuarios ni argumentos de procesos.
disco_max=${NOC_DISCO_MAX:-80}
mem_max=${NOC_MEM_MAX:-85}
carga_max=${NOC_CARGA_MAX:-2.0}
for umbral in "$disco_max" "$mem_max" "$carga_max"; do
  [[ $umbral =~ ^[0-9]+([.][0-9]+)?$ ]] || fallar 'Umbral numérico inválido'
done
exec 9>"$STATE/monitoreo.lock"
flock 9
fecha=$(date -Iseconds)
cpu=$(top -bn1 | awk '/^%Cpu/ {print}')
procesos=$(ps -eo pcpu= | awk '{n++; if ($1>0) a++} END {printf "Procesos: %d; con CPU reciente: %d\n", n, a}')
memoria=$(free -m)
disco=$(df -h /)
mem_pct=$(awk '/^Mem:/ {printf "%.2f", 100*($2-$7)/$2}' <<< "$memoria")
disco_pct=$(df -P / | awk 'NR==2 {gsub(/%/,"",$5);print $5}')
read -r carga _ < /proc/loadavg
{
  printf '%s\n%s\n%s\n' "$fecha" "$cpu" "$procesos"
  printf 'Memoria MiB (total/usada/disponible): '
  awk '/^Mem:/ {print $2,$3,$7}' <<< "$memoria"
  awk 'NR==2 {print "Disco / (tamaño/usado/libre/ocupación):",$2,$3,$4,$5}' <<< "$disco"
  printf 'Carga 1 min: %s\n' "$carga"
} > "$REPORT/monitoreo.txt"
csv=$REPORT/monitoreo.csv
[[ -s $csv ]] || printf 'fecha,disco_pct,memoria_pct,carga_1m\n' > "$csv"
printf '%s,%s,%s,%s\n' "$fecha" "$disco_pct" "$mem_pct" "$carga" >> "$csv"
for indicador in "disco $disco_pct $disco_max" "memoria $mem_pct $mem_max" "carga $carga $carga_max"; do
  read -r nombre valor umbral <<< "$indicador"
  if awk -v v="$valor" -v u="$umbral" 'BEGIN {exit !(v>u)}'; then
    mensaje="Umbral superado: $nombre $valor > $umbral"
    printf '%s | %s\n' "$fecha" "$mensaje" >> "$BASE/alertas.log"
    registro "$mensaje"
  fi
done
registro 'Reportes de monitoreo actualizados'
