#!/usr/bin/env bash
set -Eeuo pipefail
source "$(dirname -- "${BASH_SOURCE[0]}")/../lib/comun.sh"

# El argumento local permite una prueba explícita con datos sintéticos.
(( $# <= 1 )) || fallar 'Uso: analisis_logs.sh [access.log sintético]'
tmp=$(mktemp -d "$STATE/analisis.XXXXXX")
trap 'rm -rf -- "$tmp"' EXIT
if (( $# )); then
  cp -- "$1" "$tmp/origen"
  origen=${1##*/}
  registro 'Origen de análisis local'
else
  transporte
  scp -q -P 2222 "${SSH_OPTS[@]}" "$BASTION:/srv/web/logs/access.log" "$tmp/origen"
  origen='Bastion:/srv/web/logs/access.log (SCP)'
  registro 'Access log copiado por SCP'
fi
sed -E 's/\[([0-9]{2})\/([A-Za-z]{3})\/([0-9]{4}):/\[\3-\2-\1T/; s/\?[^ "]*//g' "$tmp/origen" > "$tmp/normal"
awk '{split($0,q,"\""); split(q[2],r," "); split(q[3],s," "); if (s[1] ~ /^[1-5][0-9][0-9]$/ && r[2] != "") print $1,r[2],s[1],s[2]}' "$tmp/normal" > "$tmp/campos"
filtro() {
  local codigo
  grep "$@" || { codigo=$?; [[ $codigo == 1 ]] || return "$codigo"; }
}
bre=$(filtro ' [45][0-9][0-9] [0-9][0-9]*$' "$tmp/campos" | wc -l)
corporativa=${NOC_RED_ERE:-'^(127\.|::1$|192\.0\.2\.)'}
{
  printf 'Origen: %s\n' "$origen"
  sha256sum < "$tmp/origen" | awk '{print "SHA-256 de entrada: " $1}'
  printf 'Fecha de generación: %s\nErrores 4xx/5xx (BRE): %s\n' "$(date -Iseconds)" "$bre"
  awk '{total++; cod[$3]++; ips[$1]++; rutas[$2]++; bytes+=$4}
       END {printf "Total: %d\nBytes: %d\n", total, bytes;
            for (k=100; k<=599; k++) if (k in cod) printf "Código %s: %d\n",k,cod[k]}' "$tmp/campos"
  printf '\nTop 5 IPs\n'
  awk '{n[$1]++} END {for(k in n) print n[k],k}' "$tmp/campos" | sort -k1,1nr -k2,2 | sed -n '1,5p'
  printf '\nTop 5 rutas\n'
  awk '{n[$2]++} END {for(k in n) print n[k],k}' "$tmp/campos" | sort -k1,1nr -k2,2 | sed -n '1,5p'
  printf '\nMúltiples 401 en /login (desde 2 por IP)\n'
  filtro -E ' /login 401 ' "$tmp/campos" | awk '{n[$1]++} END {for(k in n) if(n[k]>=2) print k,n[k]}'
  printf '\nAccesos a /admin\n'
  filtro -E ' /admin(/[^ ]*)? ' "$tmp/campos"
  printf '\nIPs fuera de la red corporativa\n'
  awk '{print $1}' "$tmp/campos" | sort -u | filtro -Ev -- "$corporativa"
} > "$tmp/reporte"
mv -- "$tmp/reporte" "$REPORT/reporte_logs_$(date +%F).txt"
registro 'Reporte diario de access log generado'
