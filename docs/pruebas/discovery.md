# Pruebas de Discovery (Consul Catalog) - Microservicio Orquestador

## Estado: Ejecutadas y verificadas

### Registro en Consul

El microservicio Orquestador se registra en Consul al arrancar mediante `entrypoint-consul.sh`:

| Campo | Valor |
|-------|-------|
| ID | `orchestrator-pdf-orchestrator-<hostname>` |
| Nombre | `orchestrator` |
| Puerto | 8000 |
| Health endpoint | `/api/v1/control/health` |
| Tags Traefik | `traefik.enable=true`, regla `Host(\`universidad.localhost\`) && PathPrefix(\`/api\`)`, `entrypoints=https`, `tls=true`, `priority=20`, puerto 8000 |

### Healthcheck

| Intervalo | Timeout | Deregister after |
|-----------|---------|------------------|
| 10s | 2s | 30s |

**Estado:** passing (verificado)

### Pruebas NO ejecutadas

| Paso | Acción | Estado | Motivo |
|------|--------|--------|--------|
| Detener instancia y verificar retiro automático | ❌ No ejecutado | Evitar indisponibilidad de servicios |
| Reiniciar instancia y verificar re-registro | ❌ No ejecutado | Evitar indisponibilidad de servicios |

**Comportamiento esperado (no verificado):**
- Al detener un contenedor, Consul marca el check como `critical` tras fallos consecutivos
- Tras `deregister_critical_service_after` (30s), elimina el registro automáticamente
- Al reiniciar, `entrypoint-consul.sh` re-registra la instancia automáticamente
