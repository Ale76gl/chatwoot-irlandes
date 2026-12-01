# Irlandés — integración Chatwoot 4.20.2

Estado: CANDIDATA EN INTEGRACIÓN; NO DESPLEGAR NI MIGRAR BASE DE DATOS.
Fecha de auditoría: 2026-12-01.

## Base técnica
- Producción web: Chatwoot 4.19.1 personalizado y optimizado.
- Worker: Chatwoot 4.19.1 personalizado.
- Nueva base limpia: upstream 4.20.2, Ruby 3.4.13 y Rails 8.0.5.2.
- Fork develop todavía declara 4.17.1; no debe asumirse idéntico a producción.
- Entre 4.19.1 y 4.20.2: 2.283 archivos diferentes y 23 migraciones nuevas.

## Portabilidad aplicada
- Precarga por lotes de lista de conversaciones, último entrante y conteos de no leídos; se conserva last_message_at de 4.20.2.
- Deduplicación de catálogo por ciclo de conversación y servicios de origen de mensajes.
- Mensajería con api:, adjuntos remotos restringidos a HTTPS de dominios Irlandés, skip_history_callbacks y webhooks de entrega.
- Serializador de ventana WhatsApp de 24 horas y campos personalizados de Irlandés.
- Condiciones de automatización por origen de mensaje y etiquetas.
- Carpetas de macros: modelo, controlador, rutas, parámetros, migración existente en producción y cuatro componentes Vue.
- Comentarios de Facebook: receptor personalizado adaptado para heredar Integrations::Facebook::WebhookServer con validación de integridad reforzada, más job y multimedia.

## Validaciones
- 18 archivos Ruby pasaron ruby -c.
- git diff --check sin incidencias.
- NO se ejecutaron todavía pruebas Rails 8 / Ruby 3.4.13 ni compilación de imagen 4.20.2.
- NO hubo cambios en contenedores o base de datos de producción durante esta integración.

## Bloqueos antes de despliegue
1. Revisar funciones adicionales de Kanban, WhatsApp y automatizaciones que están fuera de los archivos portados.
2. Compilar imagen inmutable de 4.20.2 con Ruby 3.4.13, Rails 8 y frontend actualizado.
3. RSpec de mensajes, macros, filtros, bandeja, webhooks y envíos; probar UI y WhatsApp de punta a punta con envíos simulados.
4. Evaluar las 23 migraciones en copia consistente de PostgreSQL; verificar índices concurrentes.
5. Actualizar web y worker coordinadamente. No habilitar orden por último mensaje hasta completar backfill de cada cuenta.
6. Preparar rollback de código y plan de restauración de datos, con ruta de Traefik a instancia paralela saludable.

## Notas
La migración personalizada del 9/11/2026 de carpetas de macros existe en producción y se conserva en la nueva rama.
El despliegue directo del web causa arranque prolongado por procesos personalizados; usar despliegue paralelo.

## Auditoría ampliada de imagen real (2026-12-01)
- Se extrajeron **73 MB** de app/lib/config/migraciones desde la imagen que atiende producción.
- Comparación con upstream v4.19.1: **85 archivos personalizados**.
- Se trasladaron 55 adicionales que no cambian en upstream 4.20.2 o no existen en el upstream; todos quedaron restringidos a la rama de actualización.
- Se fusionaron manualmente nuevas acciones comerciales, coexistencia WhatsApp en ajustes, accesos Kanban y ejecución de macros desde el editor.
- La verificación sintáctica de 20 archivos Ruby portados aprobó bajo Ruby 3.4.13.
- En 31 archivos de frontend se detectaron inicialmente 442 errores ESLint. Tras integrar traducciones, refactorizar ternarios y formatear, el control local completo concluyó con **0 errores y 60 advertencias no bloqueantes**. Las 73 etiquetas se almacenaron en es/en para preservar el texto comercial actual; falta revisar su traducción editorial al inglés.
- Una prueba de migraciones sobre base descartable con esquema upstream v4.19.1 aprobó en GitHub. **Aún falta migrar copia real y comprobar datos comerciales.**
- Este commit sigue siendo una candidata **NO PUBLICABLE** hasta revisión de lint global, integración funcional e índices sobre la copia de producción.

## Calidad final de la integración ampliada
- La primera compilación 4.20.2 personalizada aprobó en GitHub, así como la compilación posterior que incorporó los 55 archivos recuperados de producción.
- La prueba de migración del esquema oficial 4.19.1 a 4.20.2 aprobó en PostgreSQL descartable; no reemplaza migrar una copia de la base real ni pruebas de operación.
- El workflow de compatibilidad ejecuta ESLint de los 31 componentes y RSpec de mensajes, macros, WhatsApp Cloud, acciones de automatización y bandeja.
- La imagen compilada se usa solo como prueba; la publicación en producción requiere validación de los flujos y aprobaciones correspondientes.
