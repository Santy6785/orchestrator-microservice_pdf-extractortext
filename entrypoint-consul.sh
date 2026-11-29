#!/bin/sh
# ==============================================================================
# entrypoint-consul.sh - Registro y desregistro automático en Consul Catalog
#
# Uso: ./entrypoint-consul.sh <comando-de-la-aplicacion...>
#
# Variables de entorno requeridas:
#   SERVICE_NAME       Nombre del servicio en Consul (ej. "orchestrator")
#   SERVICE_PORT       Puerto interno del contenedor (ej. 8000)
#   SERVICE_HEALTH_PATH Path del endpoint de health (ej. "/api/v1/control/health")
#   CONSUL_HTTP_ADDR   Dirección de Consul (ej. "consul:8500")
#   CONSUL_HTTP_TOKEN  Token ACL de Consul (opcional)
#
# Variables opcionales con valor por defecto:
#   SERVICE_ID         ID único de instancia (default: <SERVICE_NAME>-<hostname>)
#   HEALTH_INTERVAL    Intervalo del healthcheck (default: 10s)
#   HEALTH_TIMEOUT     Timeout del healthcheck (default: 2s)
#   DEREGISTER_CRITICAL_AFTER Tiempo antes de deregistro crítico (default: 30s)
#
# Comportamiento:
#   1. Espera a que Consul esté disponible
#   2. Obtiene la IP del contenedor dinámicamente (hostname -i)
#   3. Registra la instancia en Consul con ID único, healthcheck y tags Traefik
#   4. Ejecuta la aplicación como proceso principal
#   5. Al recibir SIGTERM/SIGINT, desregistra la instancia y termina
# ==============================================================================

set -e

# --- Validación de variables requeridas ---
: "${SERVICE_NAME:?SERVICE_NAME no definida}"
: "${SERVICE_PORT:?SERVICE_PORT no definida}"
: "${SERVICE_HEALTH_PATH:?SERVICE_HEALTH_PATH no definida}"
: "${CONSUL_HTTP_ADDR:?CONSUL_HTTP_ADDR no definida}"

# --- Valores por defecto ---
SERVICE_ID="${SERVICE_ID:-${SERVICE_NAME}-$(hostname)}"
HEALTH_INTERVAL="${HEALTH_INTERVAL:-10s}"
HEALTH_TIMEOUT="${HEALTH_TIMEOUT:-2s}"
DEREGISTER_CRITICAL_AFTER="${DEREGISTER_CRITICAL_AFTER:-30s}"

# Construir header de auth si hay token
AUTH_HEADER=""
if [ -n "${CONSUL_HTTP_TOKEN:-}" ]; then
  AUTH_HEADER="-H X-Consul-Token:${CONSUL_HTTP_TOKEN}"
fi

# URL base de Consul
CONSUL_BASE="http://${CONSUL_HTTP_ADDR}"

# --- Función: esperar a Consul ---
wait_for_consul() {
  echo "[Consul] Esperando a Consul en ${CONSUL_HTTP_ADDR}..."
  i=1
  while [ $i -le 30 ]; do
    if curl -sf -o /dev/null "${CONSUL_BASE}/v1/status/leader" 2>/dev/null; then
      echo "[Consul] Consul disponible."
      return 0
    fi
    echo "[Consul] Intento ${i}/30 - Consul no disponible aún, reintentando en 2s..."
    i=$((i + 1))
    sleep 2
  done
  echo "[Consul] ERROR: Consul no disponible después de 30 intentos. Abortando registro." >&2
  return 1
}

# --- Función: obtener IP del contenedor ---
get_container_ip() {
  ip=$(hostname -i 2>/dev/null || true)
  if [ -z "$ip" ]; then
    ip=$(hostname 2>/dev/null || true)
  fi
  if [ -z "$ip" ]; then
    ip="127.0.0.1"
  fi
  echo "$ip"
}

# --- Función: registrar en Consul ---
register_service() {
  local ip
  ip=$(get_container_ip)

  echo "[Consul] Registrando servicio '${SERVICE_NAME}' con ID '${SERVICE_ID}' en ${ip}:${SERVICE_PORT}"

  # Construir JSON de registro usando printf para evitar problemas con comillas
  REGISTRY_JSON=$(printf '{"ID":"%s","Name":"%s","Address":"%s","Port":%s,"Check":{"HTTP":"http://%s:%s%s","Interval":"%s","Timeout":"%s","DeregisterCriticalServiceAfter":"%s"},"Tags":%s}' \
    "${SERVICE_ID}" "${SERVICE_NAME}" "${ip}" "${SERVICE_PORT}" \
    "${ip}" "${SERVICE_PORT}" "${SERVICE_HEALTH_PATH}" \
    "${HEALTH_INTERVAL}" "${HEALTH_TIMEOUT}" "${DEREGISTER_CRITICAL_AFTER}" \
    "${TRAEFIK_TAGS_JSON:-[]}")

  echo "[Consul] Enviando registro a ${CONSUL_BASE}/v1/agent/service/register"
  # shellcheck disable=SC2086
  response=$(curl -sf -X PUT -H "Content-Type: application/json" ${AUTH_HEADER} \
    -d "${REGISTRY_JSON}" \
    "${CONSUL_BASE}/v1/agent/service/register" 2>&1) || true

  if [ $? -eq 0 ]; then
    echo "[Consul] Registro exitoso para '${SERVICE_ID}'."
  else
    echo "[Consul] Advertencia: registro falló: ${response}" >&2
  fi
}

# --- Función: desregistrar de Consul ---
deregister_service() {
  echo "[Consul] Desregistrando servicio '${SERVICE_ID}'..."
  # shellcheck disable=SC2086
  curl -sf -X PUT ${AUTH_HEADER} \
    "${CONSUL_BASE}/v1/agent/service/deregister/${SERVICE_ID}" > /dev/null 2>&1 || true
  echo "[Consul] Desregistro completado para '${SERVICE_ID}'."
}

# --- Manejador de señales para desregistro ordenado ---
handle_shutdown() {
  echo "[Consul] Señal recibida, iniciando desregistro ordenado..."
  deregister_service
  exit 0
}

trap handle_shutdown TERM INT

# --- Ejecución principal ---
wait_for_consul || true
register_service

# Ejecutar la aplicación como proceso principal (recibe las señales)
exec "$@"
