# Pruebas de Routing (Traefik) - Microservicio Orchestrator

## Estado: Routing básico, TLS y balanceo verificados

### Routing por Host y PathPrefix

El router de Orchestrator se descubre a través de Consul Catalog y utiliza la regla `Host(`universidad.localhost`) && PathPrefix(`/api`)`, entrypoint HTTPS, TLS y backend en el puerto 8000.

| URL probada | Código HTTP | Resultado |
|---|---:|---|
| `https://universidad.localhost/` | 200 | Frontend servido correctamente |
| `https://universidad.localhost/health` | 200 | Health del Frontend |
| `https://universidad.localhost/api/v1/control/health/live` | 200 | Liveness de Orchestrator |
| `https://universidad.localhost/api/v1/control/health` | 200 | Readiness compuesta de Orchestrator, Extractor y Persistence |

### TLS

**Estado:** Funcionando. Se comprobó el acceso HTTPS a `universidad.localhost` con `curl.exe -k`. Los certificados mkcert para `universidad.localhost` y wildcards `*.universidad.localhost` están configurados en Traefik.

### Prioridad de router

| Router | Prioridad | Estado |
|---|---:|---|
| Orchestrator | 20 | Verificado para el prefijo `/api` |
| Frontend | 1 | La ruta raíz respondió 200 |

## Balanceo entre réplicas

**Estado: Validado el 2026-12-02.**

Se levantaron dos instancias con:

```powershell
docker compose up -d --scale orchestrator=2 orchestrator
docker compose ps orchestrator
```

Ambas instancias aparecieron `healthy`. Se enviaron 30 solicitudes GET independientes a `/api/v1/control/health/live`, cada una con un `X-Request-ID` distinto (`lb-test-01` a `lb-test-30`). Las 30 respondieron HTTP 200.

Se inspeccionaron los logs de ambos contenedores y se encontró la siguiente distribución:

| Instancia | Solicitudes recibidas |
|---|---:|
| orchestrator-1 | 15 |
| orchestrator-2 | 15 |
| **Total** | **30** |

Esto confirma que Traefik distribuyó tráfico entre las dos instancias. Luego se redujo el servicio a una réplica con `docker compose up -d --scale orchestrator=1 orchestrator`; la segunda instancia fue retirada y `GET /api/v1/control/health` volvió a responder HTTP 200 con Orchestrator, Extractor y Persistence saludables.

**Alcance de esta prueba:** valida distribución y reducción controlada de réplicas. No valida todavía la exclusión automática de una instancia que permanece registrada pero cuyo healthcheck pasa a estado crítico.

## Pruebas pendientes

| Prueba | Estado | Motivo |
|---|---|---|
| Retirada automática de una instancia unhealthy | Pendiente | No se simuló un healthcheck crítico manteniendo la instancia en ejecución |
| Reincorporación automática de una instancia unhealthy | Pendiente | No se midió en esta sesión |

La prueba de resiliencia de Circuit Breaker y Bulkhead se documenta en [resiliencia.md](resiliencia.md).
