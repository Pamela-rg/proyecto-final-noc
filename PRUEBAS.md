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
