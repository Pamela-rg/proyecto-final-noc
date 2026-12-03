# Reporte de pruebas del NOC

## Debian 13.7, Podman 5.4.2 rootless

El 2 de diciembre de 2026, hora local de México, la suite `pruebas/verificar.sh` terminó con código 0. La salida sin credenciales está en `evidencias/`, junto con las capturas y su índice. Solo se utilizaron solicitudes y documentos sintéticos.

| Verificación | Resultado observado |
| --- | --- |
| Puertos y estado | 2222, 8080 y 2223 en 127.0.0.1. Tres contenedores activos en red-segura y montajes compartidos verificados. |
| SSH y SFTP | Clave operativa instalada mediante ssh-copy-id. Los dos servicios rechazaron el acceso sin clave. Escritura y lectura de un documento sintético con contenido idéntico por SFTP. |
| Idempotencia | Dos redepliegues conservaron los IDs. Un redepliegue arrancó el portal detenido. |
| Monitoreo | TXT, CSV acumulativo y alertas locales activadas con umbrales de prueba. |
| Análisis local | 5 peticiones, 4 errores 4xx/5xx y 300 bytes. El 401 repetido, la ruta de administración y la IP de documentación externa se detectaron. |
| Análisis por SCP | El reporte reflejó los códigos 401, 403 y 404 generados por solicitudes HTTP locales. |
| Respaldos | Instantáneas consecutivas con commits y SHA-256 verificado para access.log y nginx.conf. |
| Auditoría | Cuenta root, error controlado para cuenta inexistente y detección de un archivo sintético 0777 en el volumen. La lectura de /home fue parcial con la cuenta sin privilegios. |
| Orquestación | Ayuda disponible, opción inválida con código 1 y ejecución completa con código 0. Se comprobaron los registros de inicio y fin. |
| Registro | Auditoría local con tres campos y comprobación de mensajes de despliegue en el journal. |

En intentos iniciales, el Podman extraído necesitó una política de imágenes y la ruta al auxiliar rootlessport. Los eventos quedaron registrados. También se corrigieron la herencia del candado por procesos persistentes, las opciones de ssh-copy-id y la lectura de la configuración desde Bastion.

## Límites

- Fedora 44 aún no estaba disponible durante esta primera etapa. La validación posterior figura al final de este reporte.
- Se validó Podman. Docker queda como segundo motor compatible en el script y pendiente de prueba.
- GitHub CLI instalado localmente devolvió código 1 por ausencia de sesión. La interfaz de control del navegador devolvió que el host no estaba disponible. El repositorio local quedó preparado y la publicación privada queda pendiente de una sesión autenticada.

## Debian 13.7 en la máquina virtual noc-debian-lab

La revisión `f7dd520` se desplegó a partir de un disco nuevo. La ISO oficial de Debian 13.7.0 amd64 netinst pasó la comprobación SHA-256. El instalador completó el sistema, los paquetes y GRUB. Volvió al menú antes de completar la configuración automática de acceso. Se comprobó la instalación en el disco y se configuró la autenticación por clave desde la consola temporal de la VM. Después se verificó por SSH el arranque normal desde GRUB.

**Entorno comprobado:** Debian 13.7 (trixie), kernel `6.12.107+deb13-amd64`, QEMU/KVM y Podman 5.4.2 rootless. La máquina Debian preexistente no se utilizó.

La suite funcional dentro de la VM devolvió **0**. El primer despliegue descargó las imágenes y construyó el servidor Alpine. Las pruebas comprobaron los tres servicios, puertos en loopback, red, montajes compartidos, rechazo de SSH sin clave, transferencia SFTP, redepliegue con IDs conservados, reinicio del portal, métricas y alertas, análisis local y por SCP, respaldos SHA-256, archivo sintético 0777 y la ejecución de las cuatro operaciones del orquestador. Se observó código 1 para el usuario inexistente y la opción inválida. El análisis del archivo sintético produjo 5 peticiones, 4 errores y 300 bytes. La auditoría de `/home` fue parcial con la cuenta de laboratorio; la del volumen de archivos tuvo cobertura completa.

Las salidas de la VM se guardaron en `evidencias/*_vm-suite-debian.txt` y el índice de capturas en `evidencias/indice-capturas.txt`. La ejecución posterior en Fedora 44 se documenta abajo. Podman cumple el requisito de motor del PDF.

Al cerrar la sesión SSH inicial, systemd detenía el gestor de usuario y los contenedores. Se habilitó la persistencia de la cuenta del laboratorio en la VM y se volvió a desplegar. La comprobación posterior a la desconexión se registra en `evidencias/vm-persistencia.txt`.

## Revalidación ampliada en Debian y Fedora 44

El 2 de diciembre de 2026, la revisión de scripts y suite `c7c8858` pasó con código 0 en Debian 13.7 con Podman 5.4.2 y en Fedora Server 44 con Podman 5.8.1. Debian reutilizó la VM existente. Fedora se instaló en una VM nueva desde la ISO x86_64 cuyo CHECKSUM validó la firma de Fedora 44 y cuyo SHA-256 coincidió.

Fedora conserva SELinux en modo enforcing. El primer intento del instalador no encontró git-core ni slirp4netns en el repositorio Server. Se agregó el repositorio Everything y se empleó passt. El primer despliegue encontró que la instalación mínima omitía systemd-pam. Se instaló ese paquete, se comprobó el gestor de usuario y la suite pasó al repetirla. No se modificaron mecanismos de seguridad del anfitrión.

En ambos sistemas se verificaron red, puertos, montajes, autenticación por clave, SFTP, recuperación del portal, alertas sin correo, rankings de cinco entradas, archivos y usuarios sintéticos, copias por SCP, hashes, commits de respaldo y opciones del orquestador. Se verificó código 1 en los fallos controlados y la continuidad de la operación posterior. La auditoría de `/home` fue parcial en ambas VMs, con nueve accesos denegados en cada una. La cobertura del volumen fue completa.

Las salidas por sistema están en `evidencias/*_debian-revalidacion.txt` y `evidencias/*_fedora44-validacion.txt`. El índice de capturas, los reportes y las bitácoras originales quedan en `evidencias/`.

## Aceptación final en las VMs existentes

El 2 de diciembre de 2026 se ejecutó la suite con Podman rootless en Debian 13.7 (5.4.2) y Fedora 44 (5.8.1, SELinux enforcing). La primera ejecución de la revisión reforzada falló en ambos invitados al expandir una variable destinada al intérprete del contenedor. Se corrigió la cita y se mantuvo la propagación de errores de `find`. La repetición final devolvió **0 en ambos sistemas**. Los hashes de los dos archivos probados aparecen en sus respectivas salidas.

| Requisito | Resultado y evidencia |
| --- | --- |
| Seis scripts y manejo de errores | Sintaxis Bash y permisos de ejecución verificados. El fallo del umbral inválido produjo código 1, quedó en syslog y la operación siguiente terminó con 0. [Debian](evidencias/entrega/suite-debian.txt), [Fedora](evidencias/entrega/suite-fedora44.txt). |
| Arquitectura y despliegue | Tres servicios activos con Podman, red `red-segura`, volúmenes compartidos y publicaciones 2222, 8080 y 2223 en loopback. Se conservaron IDs en el redepliegue y se recuperó el portal detenido. La instalación y el primer despliegue están registrados en las secciones anteriores. |
| SSH y persistencia | Se comprobó acceso con clave, rechazo sin clave en ambos servidores, SCP y SFTP con comparación de contenido. Después de cerrar SSH se abrió una conexión nueva y los tres servicios seguían activos. |
| Monitoreo | Se generaron TXT y CSV. Los umbrales normales no agregaron alertas y los excedidos escribieron alertas locales de disco y memoria. |
| Análisis | La prueba sintética produjo cinco peticiones, cuatro errores 4xx/5xx y 300 bytes. Se verificaron los 401 repetidos, la ruta de administración, una IP externa, el orden y el límite de los rankings, y los códigos 401, 403 y 404 en los datos obtenidos por SCP. |
| Respaldo y restauración | Dos instantáneas Git consecutivas, SHA-256 de `access.log` y `nginx.conf`, clon temporal y `git fsck` con código 0. |
| Auditoría | Detectó las cuatro anomalías sintéticas de cuenta y el archivo 0777 desechable. Se auditaron `/home` y el volumen sin cambiar permisos de datos reales. En ambas VMs el volumen tuvo cobertura completa. En `/home` hubo nueve denegaciones de acceso por VM con la cuenta de laboratorio y la cobertura fue parcial. [Debian](evidencias/entrega/syslog-debian.txt), [Fedora](evidencias/entrega/syslog-fedora44.txt). |
| Orquestador | Se probaron ayuda, las cuatro operaciones, ejecución conjunta, opción inválida y continuidad tras un fallo. |
| Syslog y bitácora | `/dev/log` activo y entradas de los seis scripts confirmadas en ambas VMs. Formato de tres campos verificado. [Bitácora Debian](evidencias/entrega/auditoria-debian.log), [bitácora Fedora](evidencias/entrega/auditoria-fedora44.log). |
| Capturas y video | [Capturas Debian](evidencias/entrega/debian), [capturas Fedora](evidencias/entrega/fedora44), [manifiesto](evidencias/entrega/SHA256SUMS.txt) y [video nuevo](evidencias/entrega/video-demostrativo-noc.mp4) de 5:38: grabación continua de terminal SSH en Debian y Fedora, con el segmento de la corrección de SELinux; decodificado completo y sin intervalos negros. El video anterior, de 6:00, se preservó localmente. |
| README e historial | [Instrucciones](README.md) para instalar, desplegar, operar, probar, recuperar y usar cron. El historial de `main` ya tenía 11 commits significativos antes de este cierre. |

Podman cubre el requisito del motor. El fallo previo de sockets del entorno aislado no se reprodujo en las VMs. Los comandos se ejecutaron con la cuenta de laboratorio y sin elevar privilegios. La auditoría completa de los subárboles protegidos de `/home` requeriría que un administrador autorizado realice una lectura con permisos suficientes.

## Validación de la estructura de entrega

El 3 de diciembre de 2026 se movieron los seis scripts a `scripts/`. Se verificaron sus permisos de ejecución, la sintaxis de los seis y de los auxiliares Bash, y las rutas del orquestador. En una copia temporal, el análisis sintético reportó cinco peticiones y 300 bytes. El orquestador mostró la ayuda, ejecutó monitoreo con código 0 y rechazó una opción inválida con código 1. Para esta revisión se usaron pruebas locales que no requieren detener servicios ni entrar en las VMs.

En esa revisión, el video entonces vigente (6:00) conservó su SHA-256 después del cambio de nombre y se decodificó completo. El 3 de diciembre se sustituyó por la grabación de terminal de 5:38 descrita en la sección siguiente. [Estructura](evidencias/entrega/organizacion-estructura.txt) · [Validaciones](evidencias/entrega/organizacion-validacion.txt)

## Corrección descubierta durante la grabación

La grabación mostró que Fedora podía perder acceso a `/entrada/nginx.conf` después de repetir el despliegue sin reiniciar el portal. El candado todavía relanzaba la copia antigua del script que permanecía en la raíz del invitado. Además, `install` sustituía el inode del archivo montado y el nuevo archivo perdía la etiqueta SELinux compartida. El candado ahora ejecuta `scripts/desplegar_entorno.sh`. El despliegue conserva el inode de la configuración y recupera su contexto en el montaje del proyecto cuando corresponde.

La suite final comprueba que el Bastion puede leer la configuración tras el segundo despliegue y antes de detener el portal. Se repitió después de la corrección y dio **0** en [Debian](evidencias/entrega/debian/vm-verificada/suite-final.txt) y **0** en [Fedora](evidencias/entrega/fedora44/vm-verificada/suite-final.txt). Las salidas y capturas enlazadas en la tabla anterior corresponden a la primera ronda. Los hashes de los scripts corregidos y los resultados decisivos están en las salidas finales. También se volvieron a comparar los IDs completos, las marcas de arranque y los estados en dos conexiones SSH.

El video dura **5:38**. Conserva el fallo observado y termina con la repetición exitosa en Fedora, con SELinux en enforcing, el inode estable y el respaldo verificado. [Cuadro de la corrección](evidencias/entrega/fedora44/vm-verificada/2026-12-03_003037_vmverificada-fedora44-correccion-selinux.png) · [Validación del video](evidencias/entrega/video-verificacion.txt)
