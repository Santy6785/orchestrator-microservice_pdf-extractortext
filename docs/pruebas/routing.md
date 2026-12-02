# Pruebas de Routing (Traefik) - Microservicio Orchestrator

## Estado: Routing básico y TLS verificados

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
| Frontend | No documentada aquí | La ruta raíz respondió 200 |

## Pruebas pendientes

| Prueba | Estado | Motivo |
|---|---|---|
| Balanceo entre múltiples instancias de Orchestrator | Pendiente | No se ejecutó con varias réplicas |
| Routing tras retirar una instancia unhealthy | Pendiente | No se validó con varias réplicas |
| Reincorporación de una instancia al routing | Pendiente | No se midió en esta sesión |

La prueba de resiliencia de Circuit Breaker y Bulkhead se documenta en [resiliencia.md](resiliencia.md).
