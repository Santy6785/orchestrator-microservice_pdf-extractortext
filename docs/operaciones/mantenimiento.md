# Mantenimiento - Microservicio Orquestador

## Tareas periódicas

| Tarea | Frecuencia | Comando |
|-------|------------|---------|
| Verificar salud del servicio | Semanal | `curl http://orchestrator:8000/api/v1/control/health` |
| Verificar registro en Consul | Semanal | `docker exec consul curl -s http://127.0.0.1:8500/v1/catalog/service/orchestrator` |
| Verificar logs | Semanal | `docker logs orchestrator --tail 50` |
| Ejecutar tests | Cada cambio | `uv run --extra dev pytest -q -m "not system"` |
| Ejecutar lint | Cada cambio | `uv run ruff check .` |

## Verificar salud del Orquestador

```bash
# Health check
curl -s http://orchestrator:8000/api/v1/control/health

# Respuesta esperada (200):
# {"orchestrator": "healthy", "extractor": "ok", "persistence": "ready"}
```

## Verificar registro en Consul

```bash
docker exec consul curl -s http://127.0.0.1:8500/v1/catalog/service/orchestrator
```

## Verificar logs

```bash
docker logs pdf-orchestrator --tail 50