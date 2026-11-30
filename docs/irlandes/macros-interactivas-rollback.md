# Macros interactivas + automatizaciones Irlandés (producción controlada)

## Alcance

Se trabaja sobre la imagen **real** de producción `irlandes/chatwoot:4.19.1-origin-catalog-20261127-candidate`, sin reinstalar una rama upstream que pueda borrar personalizaciones actuales. El release agrega:

- Acción de macro `send_interactive_message` con editor de texto, botones de respuesta (1 a 3, máx. 20 caracteres) y foto/video opcionales en **un solo mensaje** WhatsApp.
- Botón URL con mensaje de texto, HTTPS exclusivamente. Multimedia + URL requiere una plantilla aprobada por Meta y no se habilita con mensajes libres.
- Acción `execute_macro` en automatizaciones, limitada a macro global de la cuenta y evento `message_created` entrante, no privado, dentro de ventana de WhatsApp. Evita iniciar por mensajes salientes del propio macro.
- Condiciones existentes `equal_to`, `not_equal_to`, `contains`, `does_not_contain`, que ya tenía Chatwoot y se mantienen sin alteraciones.

**Activación en dos pasos**: las variables `IRLANDES_INTERACTIVE_MACROS_ENABLED` y `IRLANDES_AUTOMATION_MACROS_ENABLED` están desactivadas por defecto. No activar automáticamente las dos al tiempo. Primero comprobar edición y envío manual en conversación propia autorizada; solo después validar automatización con una regla de prueba aislada. Nunca activar automatizaciones nuevas sobre todas las bandejas sin filtro de bandeja y mensaje entrante.

## Protección

El backend confirma pertenencia de multimedia a la macro, formato del mensaje, HTTPS del botón URL, límite de 3 respuestas y ventana de atención. No hay endpoint público adicional. Ejecutar una macro desde una automatización no habilita macros personales ni crea acciones recursivas. Para mensajes fuera de ventana usar plantillas aprobadas; este cambio no altera ni reenvía plantillas existentes.

No existe aquí un motor de reintentos de mensajes de macro ni una reconciliación de confirmación Meta. Si Meta acepta un mensaje pero falla el acuse, **no volver a ejecutar la macro automáticamente**; cotejar con el registro del proveedor antes de reintentar. La automatización de macro queda desactivada inicialmente hasta conectar deduplicación por evento de origen.

## Snapshot y rollback

Backups del operador autorizado, **solo en VPS**:

- `/opt/irlandes-macro-release-20261130/backups/chatwoot-container-inspect.before.json`
- `/opt/irlandes-macro-release-20261130/backups/docker-compose.before.yml`
- `/opt/irlandes-macro-release-20261130/backups/prod-image-id.before.txt`
- `/opt/irlandes-macro-release-20261130/backups/chatwoot-full-before.dump`

La imagen original se encuentra por digest `sha256:08ddbc68607703a2135ba1cd44cab052da64a26c561753705697f20c456ee0ee`. Mantenerla disponible para rollback y no ejecutar `docker image prune`.

1. Ante cualquier anomalía: desactivar los dos flags y detener cualquier regla nueva; evitar nuevos mensajes.
2. Restaurar el fichero de composición original **desde copia privada** y ejecutar `docker compose -f /data/coolify/services/gbjd4tewddi9k4rdxlblezq4/docker-compose.yml up -d --no-deps chatwoot-web chatwoot-worker`. Comprobar que ambos usan exactamente el digest original.
3. Verificar la ruta HTTPS, cola Sidekiq, conversaciones existentes, envíos, plantillas, macros históricas y sincronización Chatwoot/n8n.
4. **No restaurar PostgreSQL de forma indiscriminada**: el dump es una copia de contingencia y restaurarlo entero borraría mensajes recibidos durante el release. El cambio no incorpora migraciones obligatorias ni modificaciones masivas a la DB.

No editar producción desde un worktree sucio ni reutilizar un contenedor builder como servicio. La prueba inicial debe hacerse sin enviar mensajes a clientes reales.
