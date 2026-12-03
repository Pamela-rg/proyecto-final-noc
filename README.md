# Centro de Operaciones de TI automatizado

Fuente de requisitos: las cinco páginas de `~/progra/Proyecto.pdf` (mayúscula inicial en disco).

## Plan

1. Inventariar herramientas y comprobar acceso a documentación y publicación.
2. Implementar infraestructura aislada, autenticación por clave y validación de recursos.
3. Integrar monitoreo, análisis, respaldo, auditoría y orquestación.
4. Ejecutar pruebas repetibles, conservar evidencia, registrar resultados y publicar en privado.

## Entregables

Seis scripts ejecutables, bitácora común, reporte de pruebas en Debian 12+ y Fedora 44, repositorio con cinco o más commits y video de 5–8 minutos. La bitácora de pruebas registra la cobertura observada.

## Requisitos e instalación

Use Bash 5, Podman rootless o Docker operativo, OpenSSH cliente (`ssh`, `scp`, `sftp`, `ssh-copy-id`), Git, curl, procps, awk, sed, grep, coreutils, findutils y util-linux. Los puertos 2222, 8080 y 2223 deben estar libres en localhost.

- Debian 12+: paquetes `podman openssh-client git curl procps mawk sed grep coreutils findutils util-linux`.
- Fedora 44: paquetes `podman openssh-clients git curl procps-ng gawk sed grep coreutils findutils util-linux`.

En un equipo con privilegios autorizados, instale los paquetes con `apt install` o `dnf install` según la distribución. Verifique con `podman info` o `docker info` en la cuenta que ejecutará el proyecto. En Debian 13 se ejecutó Podman 5.4.2 extraído de paquetes de Debian al directorio local excluido `.local-tools/`. Esa instalación se activa con `source .local-tools/env` en este anfitrión.

## Despliegue y operación

```bash
cd ~/proyecto_final
./desplegar_entorno.sh
./orquestador.sh -t
```

`NOC_ENGINE=podman` o `NOC_ENGINE=docker` selecciona un motor explícitamente. El despliegue usa la red `red-segura`, verifica etiquetas de propiedad y publica los tres servicios en loopback. Bastion usa LinuxServer OpenSSH Server en 2222, el portal Nginx escucha en 8080 y el servidor Alpine ofrece SFTP en 2223. Bastion monta ambos volúmenes en lectura. Nginx escribe `access.log` en `volumen_web` y SFTP escribe los documentos de laboratorio en `volumen_archivos`.

La imagen de Bastion recibe una clave inicial por archivo. `ssh-copy-id` instala la clave operativa a través de esa sesión y después se retira la clave inicial. Ambos servidores exigen clave pública. La identidad y las claves públicas de host verificadas desde el motor viven en `.estado/` con acceso local restringido.

| Comando | Resultado |
| --- | --- |
| `./monitoreo.sh` | `reportes/monitoreo.txt`, CSV acumulativo y avisos locales |
| `./analisis_logs.sh` | SCP desde Bastion y reporte diario `reporte_logs_AAAA-MM-DD.txt` |
| `./analisis_logs.sh fixtures/access.txt` | Prueba local con cinco peticiones sintéticas |
| `./respaldo_versionado.sh` | Instantánea por SCP, verificación SHA-256 y commit local en `respaldos/` |
| `./auditoria_seguridad.sh [usuario]` | CSV de cuentas y permisos, más resumen TXT |
| `./orquestador.sh -h` | Opciones `-m -l -r -a -t -h`; estados en `operaciones.log` |

Umbrales configurables mediante `NOC_DISCO_MAX` (80 %), `NOC_MEM_MAX` (85 %) y `NOC_CARGA_MAX` (2.0). Los avisos se escriben en `alertas.log`. La expresión de red corporativa se configura con `NOC_RED_ERE`; el valor de laboratorio admite loopback y 192.0.2.0/24. Use exclusivamente solicitudes y documentos sintéticos. La auditoría anonimiza las cuentas y reporta conteos de permisos. La cobertura de `/home` se marca parcial si el usuario ejecutor carece de acceso a parte del árbol.

Los seis scripts registran en `auditoria.log` y en syslog mediante `logger`. Los códigos de operación son 0 para éxito y 1 para error. Los eventos de monitoreo pueden incluir alertas aun cuando la medición se completó correctamente.

## Pruebas y recuperación

Ejecute `./pruebas/verificar.sh` para validar sintaxis, puertos, red, volúmenes, rechazo sin clave, transferencia SFTP, redepliegue con IDs conservados, recuperación del portal, métricas, alertas, BRE/ERE, SCP, integridad de respaldos, permisos 0777 y estados de orquestación. La prueba detiene y reinicia únicamente el portal del proyecto y usa archivos sintéticos temporales.

Para reproducir la prueba de Fedora 44, compruebe primero `cat /etc/os-release` y `podman info`. Clone este proyecto en `~/proyecto_final`, ejecute la misma suite con `NOC_ENGINE=podman` y conserve la salida y el código de retorno en `evidencias/`. Las realizaciones observadas se describen en [PRUEBAS.md](PRUEBAS.md).

Si un servicio quedó detenido, corrija la causa y repita `./desplegar_entorno.sh`. Confirme los puertos y revise `auditoria.log`, el estado del motor y los logs del contenedor correspondiente. Si cambia inesperadamente una clave de host, confirme primero la propiedad y causa del cambio y preserve una copia de `.estado/known_hosts` antes de actualizar la confianza. El despliegue detiene el proceso si encuentra nombres de recursos que no pertenecen al proyecto.

Para verificar o recuperar una instantánea, copie el directorio de respaldo a un directorio de recuperación y seleccione el commit con `git log` y `git switch --detach <commit>`. Ejecute allí `sha256sum -c SHA256SUMS` antes de usar los archivos. Ante un respaldo incompleto, preserve y revise `git -C respaldos status` y el manifiesto antes de repetir la operación.

Cron opcional, con el motor ya accesible para la cuenta que ejecuta cron.

```cron
*/15 * * * * cd "$HOME/proyecto_final" && ./orquestador.sh -t >> "$HOME/proyecto_final/cron.log" 2>&1
```

## Referencias de implementación

- [LinuxServer OpenSSH Server](https://docs.linuxserver.io/images/docker-openssh-server/)
- [Podman run](https://docs.podman.io/en/stable/markdown/podman-run.1.html)
- [Docker run](https://docs.docker.com/reference/cli/docker/container/run/)
- [Publicación de puertos en Docker](https://docs.docker.com/engine/network/port-publishing/)

## Laboratorio Debian aislado

La máquina virtual `noc-debian-lab` se preparó con la ISO oficial de Debian 13.7.0 amd64 netinst y QEMU/KVM. Su directorio local `.estado/noc-debian-lab/` contiene el disco QCOW2, la configuración de arranque y la identidad de transporte. Esos archivos están excluidos de Git. La VM tiene 4 vCPU, 4096 MiB de RAM, un disco de 24 GiB y NAT de usuario. Su SSH solo se reenvía al anfitrión en `127.0.0.1:49222`. Los tres puertos NOC se publican en el loopback del invitado.

Para entrar en esta VM desde el anfitrión, use `.estado/noc-debian-lab/conectar` desde el directorio del proyecto. Si está apagada, ejecute primero `.estado/noc-debian-lab/arrancar`. Dentro del invitado, `cd ~/proyecto_final && NOC_ENGINE=podman ./pruebas/verificar.sh` repite la suite. La ISO de la instalación se verificó con el manifiesto oficial SHA-256. La conexión al invitado valida la clave de host obtenida desde su consola.

Para repetir la instalación en otra máquina, use una ISO oficial amd64, disco virtual dedicado, NAT de usuario con una publicación SSH en loopback y un usuario del laboratorio con autenticación por clave. Instale Podman, uidmap, passt, git, curl, procps y los paquetes cliente y servidor de OpenSSH. Copie el código versionado a `~/proyecto_final` dentro de la VM. Consulte la [guía de instalación automatizada de Debian](https://www.debian.org/releases/trixie/amd64/apbs04.en.html) y la [documentación de QEMU](https://www.qemu.org/docs/master/system/invocation.html) para preparar una instalación desatendida.

En esta VM se habilitó la persistencia de la cuenta de laboratorio con systemd-logind para que Podman rootless conserve los servicios al cerrar la conexión SSH. Tras apagar y volver a arrancar la VM, ejecute `./desplegar_entorno.sh` dentro del invitado.

## Laboratorio Fedora 44 aislado

La VM `fedora44-noc-lab` usa QEMU/KVM, 4 vCPU, 6 GiB de RAM, disco QCOW2 de 32 GiB y NAT de usuario. Su SSH por clave solo se reenvía a `127.0.0.1:49244` en el anfitrión. Los puertos NOC quedan en loopback dentro de la VM. La edición Server Netinstall permite instalación desatendida por Kickstart. El instalador de Workstation Live no admite ese flujo.

En una instalación mínima incluya `systemd-pam` junto con Podman, passt, Netavark, Aardvark DNS, OpenSSH cliente y servidor, git-core, curl, procps-ng e iproute. Habilite la persistencia de la cuenta de laboratorio mediante `loginctl enable-linger` con privilegios dentro del invitado. Mantenga SELinux en modo enforcing. La máquina local se administra con `.estado/fedora44-noc-lab/conectar`, o con `.estado/fedora44-noc-lab/arrancar` si está apagada.

La suite comprueba también los límites de los rankings, los umbrales normales y excedidos, los casos sintéticos de usuarios y la propagación de errores del orquestador. La auditoría de `/home` cuenta accesos denegados y omite las rutas de los reportes.

## Evidencia de entrega

La [matriz de aceptación](PRUEBAS.md) enlaza las salidas de Debian 13.7 y Fedora 44. El directorio [evidencias/entrega](evidencias/entrega) contiene capturas de terminal, bitácoras de las pruebas y la [demostración de seis minutos](evidencias/entrega/demostracion-final.mp4). Compruebe su integridad desde la raíz con `sha256sum -c evidencias/entrega/SHA256SUMS.txt`.

Repita la suite en cada VM con `NOC_ENGINE=podman ./pruebas/verificar.sh`. La suite clona el repositorio de respaldos en un directorio temporal, verifica SHA-256 y ejecuta `git fsck`. Las pruebas usan alertas en archivo y no requieren correo. Al concluir, abra una conexión SSH nueva y confirme con `podman ps` y `curl -fsS http://127.0.0.1:8080/` que los servicios siguen activos.

La bitácora operativa `auditoria.log` se genera en cada instalación. En Git se incluyen extractos de las dos ejecuciones de cierre con formato `fecha | script | mensaje`, además de salidas revisadas, capturas y video. El historial operativo del anfitrión, las claves, los discos, las ISO, los bundles y los demás archivos de trabajo se conservan localmente.
