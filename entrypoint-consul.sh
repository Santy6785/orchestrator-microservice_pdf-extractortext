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
#   TRAEFIK_TAGS_JSON  JSON de tags de Traefik (default: [])
#   SERVICE_ADDRESS    Dirección IP a registrar (opcional, sobrescribe detección)
#
# Comportamiento:
#   #   1. Espera a que Consul esté disponible (máximo 10 intentos, aproximadamente 28 segundos).
#   2. Si Consul no está disponible, imprime advertencia y continúa el arranque
#      de la aplicación sin registrarse (fallo no bloqueante).
#   3. Obtiene la IP del contenedor dinámicamente (hostname -i).
#   4. Valida la dirección antes de registrarla.
#   5. Registra la instancia en Consul con ID único, healthcheck y tags Traefik.
#   6. Ejecuta la aplicación como proceso hijo y espera su finalización.
#   7. Al recibir SIGTERM/SIGINT, envía señal a la aplicación hija para apagar
#      ordenadamente, luego desregistra la instancia de Consul y termina.
#
# El shell permanece como PID 1 para poder capturar señales y realizar el
# desregistro ordenado al detener el contenedor.
# ==============================================================================

set -e

: "${SERVICE_NAME:?SERVICE_NAME no definida}"
: "${SERVICE_PORT:?SERVICE_PORT no definida}"
: "${SERVICE_HEALTH_PATH:?SERVICE_HEALTH_PATH no definida}"
: "${CONSUL_HTTP_ADDR:?CONSUL_HTTP_ADDR no definida}"

SERVICE_ID="${SERVICE_ID:-${SERVICE_NAME}-$(hostname)}"
HEALTH_INTERVAL="${HEALTH_INTERVAL:-10s}"
HEALTH_TIMEOUT="${HEALTH_TIMEOUT:-2s}"
DEREGISTER_CRITICAL_AFTER="${DEREGISTER_CRITICAL_AFTER:-30s}"

CONSUL_BASE="http://${CONSUL_HTTP_ADDR}"
APP_PID=""
SHUTTING_DOWN=0
SERVICE_REGISTERED=0

CONNECT_TIMEOUT=3
MAX_TIMEOUT=8

# --- Validaciones ---

is_valid_port() {
  case "$1" in
    ''|*[!0-9]*) return 1 ;;
  esac

  [ "${#1}" -le 5 ] || return 1
  [ "$1" -ge 1 ] && [ "$1" -le 65535 ]
}

is_valid_ip() {
  ip="$1"

  case "$ip" in
    ''|*[!0-9.]*) return 1 ;;
  esac

  old_ifs="$IFS"
  IFS='.'
  set -- $ip
  IFS="$old_ifs"

  [ "$#" -eq 4 ] || return 1

  for octet in "$@"; do
    case "$octet" in
      ''|*[!0-9]*) return 1 ;;
    esac

    [ "${#octet}" -le 3 ] || return 1

    if [ "${#octet}" -gt 1 ] && [ "${octet#0}" != "$octet" ]; then
      return 1
    fi

    [ "$octet" -le 255 ] || return 1
  done

  [ "$ip" != "127.0.0.1" ] || return 1
  [ "$ip" != "0.0.0.0" ] || return 1

  return 0
}

# --- Consul HTTP ---

consul_curl() {
  if [ -n "${CONSUL_HTTP_TOKEN:-}" ]; then
    curl "$@" -H "X-Consul-Token: ${CONSUL_HTTP_TOKEN}"
  else
    curl "$@"
  fi
}

# --- Obtener IP ---

get_container_ip() {
  # Si se configuró explícitamente una dirección, utilizarla.
  if [ -n "${SERVICE_ADDRESS:-}" ]; then
    printf '%s\n' "$SERVICE_ADDRESS"
    return 0
  fi

  # Obtener las direcciones IP disponibles y seleccionar
  # la primera IPv4 válida que no sea loopback ni unspecified.
  hostname -i 2>/dev/null | python -c '
import ipaddress
import sys

for candidate in sys.stdin.read().split():
    try:
        address = ipaddress.ip_address(candidate)
    except ValueError:
        continue

    if (
        address.version == 4
        and not address.is_loopback
        and not address.is_unspecified
    ):
        print(address)
        sys.exit(0)

sys.exit(1)
'
}

# --- Esperar a Consul (tiempo limitado) ---

wait_for_consul() {
  echo "[Consul] Esperando a Consul en ${CONSUL_HTTP_ADDR}..."

  i=1
  while [ "$i" -le 10 ]; do
    [ "$SHUTTING_DOWN" -eq 1 ] && return 1

    if curl --connect-timeout 1 --max-time 1 \
      -sf -o /dev/null "${CONSUL_BASE}/v1/status/leader" 2>/dev/null; then
      echo "[Consul] Consul disponible."
      return 0
    fi

    echo "[Consul] Intento ${i}/10 fallido."
    i=$((i + 1))

    if [ "$i" -le 10 ]; then
      sleep 2
    fi
  done

  echo "[Consul] ADVERTENCIA: Consul no disponible. La aplicación arrancará sin registro." >&2
  return 1
}

# --- Construir JSON de registro ---

build_registration_json() {
  SERVICE_NAME="$SERVICE_NAME" \
  SERVICE_ID="$SERVICE_ID" \
  SERVICE_ADDRESS="$1" \
  SERVICE_PORT="$SERVICE_PORT" \
  SERVICE_HEALTH_PATH="$SERVICE_HEALTH_PATH" \
  HEALTH_INTERVAL="$HEALTH_INTERVAL" \
  HEALTH_TIMEOUT="$HEALTH_TIMEOUT" \
  DEREGISTER_CRITICAL_AFTER="$DEREGISTER_CRITICAL_AFTER" \
  TRAEFIK_TAGS_JSON="${TRAEFIK_TAGS_JSON:-[]}" \
  python -c '
import json
import os
import sys

try:
    tags = json.loads(os.environ["TRAEFIK_TAGS_JSON"])
    if not isinstance(tags, list) or not all(isinstance(t, str) for t in tags):
        raise ValueError("TRAEFIK_TAGS_JSON debe ser un array de strings")

    service = {
        "ID": os.environ["SERVICE_ID"],
        "Name": os.environ["SERVICE_NAME"],
        "Address": os.environ["SERVICE_ADDRESS"],
        "Port": int(os.environ["SERVICE_PORT"]),
        "Tags": tags,
        "Check": {
            "HTTP": "http://{}:{}{}".format(
                os.environ["SERVICE_ADDRESS"],
                os.environ["SERVICE_PORT"],
                os.environ["SERVICE_HEALTH_PATH"]
            ),
            "Interval": os.environ["HEALTH_INTERVAL"],
            "Timeout": os.environ["HEALTH_TIMEOUT"],
            "DeregisterCriticalServiceAfter": os.environ["DEREGISTER_CRITICAL_AFTER"]
        }
    }

    print(json.dumps(service))
except Exception as e:
    print("[Consul] Error construyendo JSON: {}".format(e), file=sys.stderr)
    sys.exit(1)
'
}

# --- Registrar servicio ---

register_service() {
  ip="$1"

  if ! is_valid_port "$SERVICE_PORT"; then
    echo "[Consul] ERROR: Puerto inválido: ${SERVICE_PORT}" >&2
    return 1
  fi

  if ! json=$(build_registration_json "$ip"); then
    return 1
  fi

  echo "[Consul] Registrando '${SERVICE_NAME}' (${SERVICE_ID}) en ${ip}:${SERVICE_PORT}..."

  i=1
  while [ "$i" -le 3 ]; do
    [ "$SHUTTING_DOWN" -eq 1 ] && return 1

    if consul_curl \
      --connect-timeout "$CONNECT_TIMEOUT" \
      --max-time "$MAX_TIMEOUT" \
      -sf -X PUT \
      -H "Content-Type: application/json" \
      -d "$json" \
      "${CONSUL_BASE}/v1/agent/service/register" \
      >/dev/null 2>&1; then

      SERVICE_REGISTERED=1
      echo "[Consul] Registro exitoso."
      return 0
    fi

    echo "[Consul] Falló el registro (${i}/3)." >&2
    i=$((i + 1))

    if [ "$i" -le 3 ]; then
      sleep 2
    fi
  done

  echo "[Consul] ERROR: No se pudo registrar el servicio." >&2
  return 1
}

# --- Desregistrar servicio ---

deregister_service() {
  [ "$SERVICE_REGISTERED" -eq 1 ] || return 0

  echo "[Consul] Desregistrando '${SERVICE_ID}'..."

  if consul_curl \
    --connect-timeout 3 \
    --max-time 5 \
    -sf -X PUT \
    "${CONSUL_BASE}/v1/agent/service/deregister/${SERVICE_ID}" \
    >/dev/null 2>&1; then

    SERVICE_REGISTERED=0
    echo "[Consul] Desregistro exitoso."
    return 0
  fi

  echo "[Consul] ADVERTENCIA: Falló el desregistro." >&2
  return 1
}

# --- Manejo de señales ---

handle_shutdown() {
  [ "$SHUTTING_DOWN" -eq 1 ] && return

  SHUTTING_DOWN=1
  echo "[INFO] Señal de apagado recibida."

  if [ -n "$APP_PID" ]; then
    kill -TERM "$APP_PID" 2>/dev/null || true
  fi
}

trap 'handle_shutdown' TERM INT

# --- Inicio ---

wait_for_consul || true

if [ "$SHUTTING_DOWN" -eq 1 ]; then
  deregister_service || true
  exit 0
fi

ip=$(get_container_ip 2>/dev/null || true)

if is_valid_ip "$ip"; then
  register_service "$ip" || true
else
  echo "[Consul] ADVERTENCIA: IP inválida (${ip}). No se registrará el servicio." >&2
fi

if [ "$SHUTTING_DOWN" -eq 1 ]; then
  deregister_service || true
  exit 0
fi

echo "[INFO] Iniciando aplicación: $*"

"$@" &
APP_PID=$!

if [ "$SHUTTING_DOWN" -eq 1 ]; then
  kill -TERM "$APP_PID" 2>/dev/null || true
fi

APP_EXIT_CODE=0

while true; do
  if wait "$APP_PID"; then
    APP_EXIT_CODE=0
  else
    APP_EXIT_CODE=$?
  fi

  if [ "$SHUTTING_DOWN" -eq 1 ] &&
     kill -0 "$APP_PID" 2>/dev/null; then
    continue
  fi

  break
done

deregister_service || true

echo "[INFO] Aplicación finalizada con código ${APP_EXIT_CODE}."
exit "$APP_EXIT_CODE"