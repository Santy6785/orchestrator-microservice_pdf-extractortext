# Pruebas de Discovery (Consul Catalog) - Microservicio Orquestador

## Estado: Registro y healthcheck verificados

### Registro en Consul

El microservicio Orchestrator se registra en Consul al arrancar mediante `entrypoint-consul.sh`:

| Campo | Valor |
|---|---|
| Nombre | `orchestrator` |
| Puerto | 8000 |
| Health endpoint | `/api/v1/control/health/live` |
| Tags Traefik | `traefik.enable=true`, regla `Host(`universidad.localhost`) && PathPrefix(`/api`)`, entrypoint `https`, TLS habilitado, prioridad 20 y puerto backend 8000 |

### Healthcheck

| Parámetro | Valor |
|---|---|
| Intervalo | 10s |
| Timeout | 2s |
| Deregister after | 30s |
| Estado observado | `passing` |

**Importante:** Orchestrator se registra usando liveness y no readiness. `/api/v1/control/health/live` verifica que el proceso responda sin depender de Extractor o Persistence. `/api/v1/control/health/ready` comprueba también ambas dependencias y puede devolver 503 si alguna está caída.

### Prueba de dependencia caída

1. Con los cuatro servicios registrados y saludables, se detuvo Persistence mediante `docker compose stop persistence`.
2. Consul dejó de mostrar Persistence como instancia saludable.
3. Orchestrator permaneció registrado y su check continuó en `passing`.
4. Se inició Persistence nuevamente.
5. Los servicios volvieron a estar saludables y readiness respondió correctamente.

**Resultado:** validado que una caída de Persistence no provoca la desregistración de Orchestrator, porque el check de Consul utiliza liveness.

### Pruebas pendientes

| Paso | Acción | Estado |
|---|---|---|
| Retiro automático de una instancia Orchestrator detenida | Pendiente | No se midió el ciclo completo de deregistro |
| Re-registro después de reiniciar Orchestrator | Pendiente | No se validó en esta sesión |
| Retirada y reincorporación de instancias backend en Traefik | Pendiente | No se probó con varias réplicas |
