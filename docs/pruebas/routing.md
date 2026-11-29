# Pruebas de Routing (Traefik) - Microservicio Orquestador

## Estado: Ejecutadas y verificadas

### Routing por Host y PathPrefix

**Resultado:** El routing funciona correctamente a través de Traefik + Consul Catalog.

| URL probada | Código HTTP | Significado |
|-------------|-------------|-------------|
| `https://universidad.localhost/api/v1/control/health` | **200** | ✅ Routing OK |

**Comando utilizado:**
```bash
docker exec consul curl -s -o /dev/null -w "%{http_code}" -H "Host: universidad.localhost" https://traefik:443/api/v1/control/health -k
```

## TLS

**Estado:** Funcionando. Los certificados mkcert para `universidad.localhost` y wildcards `*.universidad.localhost` están configurados en Traefik.

## Prioridad de router

| Router | Prioridad | Estado |
|--------|-----------|--------|
| Orchestrator | 20 | ✅ Verificado (ruta `/api` tiene prioridad sobre `/`) |

## Pruebas NO ejecutadas

| Prueba | Estado | Motivo |
|--------|--------|--------|
| Balanceo de carga entre múltiples instancias | ❌ No ejecutado | Requiere múltiples réplicas en ejecución |
| Routing tras eliminación de instancia | ❌ No ejecutado | Requiere detener instancia |
| Routing tras reinicio de instancia | ❌ No ejecutado | Requiere detener instancia |
