ARG WEB_BASE=irlandes/chatwoot:4.19.1-first-incoming-20261123
ARG WORKER_BASE=irlandes/chatwoot:4.19.1-julian-handoff-20261125
FROM ${WORKER_BASE} AS deployed-worker
FROM ${WEB_BASE}
COPY --from=deployed-worker /app/app/services/whatsapp/providers/whatsapp_cloud_service.rb /app/app/services/whatsapp/providers/whatsapp_cloud_service.rb
COPY app/ /app/app/
COPY lib/ /app/lib/
COPY public/vite/ /app/public/vite/
