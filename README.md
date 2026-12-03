# Centro de Operaciones de TI automatizado

Fuente de requisitos: las cinco páginas de `~/progra/Proyecto.pdf` (mayúscula inicial en disco).

El NOC automatiza el despliegue de un Bastion SSH, un portal Nginx y un servidor de archivos. Los scripts monitorean el sistema, analizan el tráfico, respaldan los logs y la configuración, y auditan cuentas y permisos.

## Estructura y entregables

| Ruta | Contenido |
| --- | --- |
| [`scripts/`](scripts) | Seis scripts Bash ejecutables del NOC |
| `lib/`, `infra/`, `fixtures/` | Biblioteca compartida, configuración de contenedores y datos sintéticos |
| [`pruebas/`](pruebas) | Suite funcional de Bash |
| [`PRUEBAS.md`](PRUEBAS.md) | Matriz de aceptación y resultados de Debian y Fedora |
| [`evidencias/entrega/`](evidencias/entrega) | Capturas, bitácoras, sumas SHA-256 y video demostrativo |
| `auditoria.log`, `reportes/`, `respaldos/` | Salidas generadas localmente durante la operación |

## Requisitos e instalación

Use Bash 5, Podman rootless o Docker operativo, OpenSSH cliente (`ssh`, `scp`, `sftp`, `ssh-copy-id`), Git, curl, procps, awk, sed, grep, coreutils, findutils y util-linux. Los puertos 2222, 8080 y 2223 deben estar libres en localhost.

- Debian 12+: paquetes `podman openssh-client git curl procps mawk sed grep coreutils findutils util-linux`.
- Fedora 44: paquetes `podman openssh-clients git curl procps-ng gawk sed grep coreutils findutils util-linux`.

En un equipo con privilegios autorizados, instale los paquetes con `apt install` o `dnf install` según la distribución. Verifique con `podman info` o `docker info` en la cuenta que ejecutará el proyecto. En Debian 13 se ejecutó Podman 5.4.2 extraído de paquetes de Debian al directorio local excluido `.local-tools/`. Esa instalación se activa con `source .local-tools/env` en este anfitrión.

## Despliegue y operación

```bash
cd ~/proyecto_final
./scripts/desplegar_entorno.sh
./scripts/orquestador.sh -t
```

`NOC_ENGINE=podman` o `NOC_ENGINE=docker` selecciona un motor explícitamente. El despliegue usa la red `red-segura`, verifica etiquetas de propiedad y publica los tres servicios en loopback. Bastion usa LinuxServer OpenSSH Server en 2222, el portal Nginx escucha en 8080 y el servidor Alpine ofrece SFTP en 2223. Bastion monta ambos volúmenes en lectura. Nginx escribe `access.log` en `volumen_web` y SFTP escribe los documentos de laboratorio en `volumen_archivos`.

La imagen de Bastion recibe una clave inicial por archivo. `ssh-copy-id` instala la clave operativa a través de esa sesión y después se retira la clave inicial. Ambos servidores exigen clave pública. La identidad y las claves públicas de host verificadas desde el motor viven en `.estado/` con acceso local restringido.

| Comando | Resultado |
| --- | --- |
| `./scripts/monitoreo.sh` | `reportes/monitoreo.txt`, CSV acumulativo y avisos locales |
| `./scripts/analisis_logs.sh` | SCP desde Bastion y reporte diario `reporte_logs_AAAA-MM-DD.txt` |
| `./scripts/analisis_logs.sh fixtures/access.txt` | Prueba local con cinco peticiones sintéticas |
| `./scripts/respaldo_versionado.sh` | Instantánea por SCP, verificación SHA-256 y commit local en `respaldos/` |
| `./scripts/auditoria_seguridad.sh [usuario]` | CSV de cuentas y permisos, más resumen TXT |
| `./scripts/orquestador.sh -h` | Opciones `-m -l -r -a -t -h`; estados en `operaciones.log` |

Umbrales configurables mediante `NOC_DISCO_MAX` (80 %), `NOC_MEM_MAX` (85 %) y `NOC_CARGA_MAX` (2.0). Los avisos se escriben en `alertas.log`. La expresión de red corporativa se configura con `NOC_RED_ERE`; el valor de laboratorio admite loopback y 192.0.2.0/24. Use exclusivamente solicitudes y documentos sintéticos. La auditoría anonimiza las cuentas y reporta conteos de permisos. La cobertura de `/home` se marca parcial si el usuario ejecutor carece de acceso a parte del árbol.

Los seis scripts registran en `auditoria.log` y en syslog mediante `logger`. Los códigos de operación son 0 para éxito y 1 para error. Los eventos de monitoreo pueden incluir alertas aun cuando la medición se completó correctamente.

## Pruebas y recuperación

Ejecute `./pruebas/verificar.sh` para validar sintaxis, puertos, red, volúmenes, rechazo sin clave, transferencia SFTP, redepliegue con IDs conservados, recuperación del portal, métricas, alertas, BRE/ERE, SCP, integridad de respaldos, permisos 0777 y estados de orquestación. La prueba detiene y reinicia únicamente el portal del proyecto y usa archivos sintéticos temporales.

Para reproducir la prueba de Fedora 44, compruebe primero `cat /etc/os-release` y `podman info`. Clone este proyecto en `~/proyecto_final`, ejecute la misma suite con `NOC_ENGINE=podman` y conserve la salida y el código de retorno en `evidencias/`. Las realizaciones observadas se describen en [PRUEBAS.md](PRUEBAS.md).

Si un servicio quedó detenido, corrija la causa y repita `./scripts/desplegar_entorno.sh`. Confirme los puertos y revise `auditoria.log`, el estado del motor y los logs del contenedor correspondiente. Si cambia inesperadamente una clave de host, confirme primero la propiedad y causa del cambio y preserve una copia de `.estado/known_hosts` antes de actualizar la confianza. El despliegue detiene el proceso si encuentra nombres de recursos que no pertenecen al proyecto.

Para verificar o recuperar una instantánea, copie el directorio de respaldo a un directorio de recuperación y seleccione el commit con `git log` y `git switch --detach <commit>`. Ejecute allí `sha256sum -c SHA256SUMS` antes de usar los archivos. Ante un respaldo incompleto, preserve y revise `git -C respaldos status` y el manifiesto antes de repetir la operación.

Cron opcional, con el motor ya accesible para la cuenta que ejecuta cron.

```cron
*/15 * * * * cd "$HOME/proyecto_final" && ./scripts/orquestador.sh -t >> "$HOME/proyecto_final/cron.log" 2>&1
```

## Resultados comprobados y límites

La suite funcional del 3 de diciembre de 2026 terminó con código 0 en Debian 13.7 con Podman 5.4.2 y Fedora 44 con Podman 5.8.1 y SELinux enforcing. Se comprobó la persistencia de los tres servicios tras reconectar por SSH, la restauración de respaldos y los registros de los seis scripts en syslog. La lectura de `/home` quedó parcial por nueve denegaciones por VM. El volumen de archivos sí se auditó por completo. Podman fue el motor probado.

Para repetir las pruebas en una VM, ejecute `NOC_ENGINE=podman ./pruebas/verificar.sh`. En el laboratorio existente, los accesos locales están en `.estado/noc-debian-lab/conectar` y `.estado/fedora44-noc-lab/conectar`. Las configuraciones y credenciales de esas VMs son locales.

## Evidencia de entrega

La [matriz de aceptación](PRUEBAS.md) enlaza las salidas de Debian 13.7 y Fedora 44. El directorio [evidencias/entrega](evidencias/entrega) contiene capturas de terminal, bitácoras de las pruebas y la [grabación de terminal en ambos invitados](evidencias/entrega/video-demostrativo-noc.mp4). Compruebe su integridad desde la raíz con `sha256sum -c evidencias/entrega/SHA256SUMS.txt`.

Repita la suite en cada VM con `NOC_ENGINE=podman ./pruebas/verificar.sh`. La suite clona el repositorio de respaldos en un directorio temporal, verifica SHA-256 y ejecuta `git fsck`. Las pruebas usan alertas en archivo y no requieren correo. Al concluir, abra una conexión SSH nueva y confirme con `podman ps` y `curl -fsS http://127.0.0.1:8080/` que los servicios siguen activos.

La bitácora operativa `auditoria.log` se genera en cada instalación con formato `fecha | script | mensaje`. Las salidas de cada ejecución conservan un extracto de esa bitácora y un conteo separado del journal. El historial operativo del anfitrión, las claves, los discos, las ISO, los bundles y los demás archivos de trabajo se conservan localmente.

Los archivos `evidencias/demostracion-noc.mp4` y `evidencias/demostracion-noc-debian-vm.mp4` son grabaciones auxiliares históricas, junto con la secuencia previa de capturas archivada en `evidencias/archivo-historico/`. Los clips de trabajo en `.local-tools/` se conservan localmente.
