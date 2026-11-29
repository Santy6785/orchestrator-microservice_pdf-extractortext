# Controles de Acceso - Microservicio Orquestador

## Acceso a los endpoints

| Servicio | Acceso desde host | Acceso desde red Docker | Método de autenticación |
|----------|-------------------|-------------------------|------------------------|
| Orquestador (público) | No (solo vía Traefik) | Sí (puerto 8000) | Ninguno (red interna) |
| Orquestador (interno) | No | Sí (puerto 8000) | `INTERNAL_CONTROL_TOKEN` para `/pause`, `/resume`, `/shutdown`, `/metrics`, `/trace` |

## Endpoints públicos (vía Traefik)

| Método | Ruta | Descripción |
|--------|------|-------------|
| `POST` | `/api/v1/documents/upload` | Sube y procesa un PDF |
| `GET` | `/api/v1/documents/` | Listado paginado de documentos |
| `GET` | `/api/v1/documents/{id}` | Obtiene un documento por ID |
| `GET` | `/api/v1/documents/{document_id}/download` | Descarga texto extraído como Markdown |
| `DELETE` | `/api/v1/documents/{document_id}` | Elimina un documento por ID |
| `GET` | `/api/v1/control/health` | Health check |

## Endpoints internos (NO expuestos por Traefik)

| Método | Ruta | Descripción | Acceso |
|--------|------|-------------|--------|
| `POST` | `/api/v1/control/pause` | Pausa el servicio | `INTERNAL_CONTROL_TOKEN` |
| `POST` | `/api/v1/control/resume` | Reanuda el servicio | `INTERNAL_CONTROL_TOKEN` |
| `POST` | `/api/v1/control/shutdown` | Apagado seguro con drenado | `INTERNAL_CONTROL_TOKEN` |
| `GET` | `/api/v1/control/trace` | Último request/response | `INTERNAL_CONTROL_TOKEN` |
| `GET` | `/api/v1/control/metrics` | Métricas operativas | `INTERNAL_CONTROL_TOKEN` |

## Red Docker

| Red | Propósito | Contenedores |
|-----|-----------|--------------|
| `pdf-extractortext_pdf-network` | Red externa compartida | Consul, Traefik, MongoDB, todos los microservicios |

## Recomendaciones de producción

1. Rotar `INTERNAL_CONTROL_TOKEN` periódicamente
2. Usar Docker Secrets para gestión de secretos
3. Restringir acceso a la red Docker solo a hosts confiables
