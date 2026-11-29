# Arquitectura del Microservicio Orquestador

## Descripción

El microservicio Orquestador es el componente central del ecosistema PDF Extractor Text. Recibe solicitudes de PDF del frontend, las envía al microservicio Extractor para procesamiento, y coordina la persistencia de resultados vía el microservicio Persistence.

## Arquitectura

```mermaid
flowchart TD
    subgraph Internet["Internet / Clientes"]
        C[Clientes / Navegadores]
    end

    subgraph Traefik["Traefik v3.6 (Reverse Proxy + Consul Catalog)"]
        T80[Puerto 80: HTTP → HTTPS]
        T443[Puerto 443: HTTPS]
    end

    subgraph Consul["Consul Server (modo bootstrap)"]
        C8500[Puerto 8500: HTTP API]
    end

    subgraph Backend["Microservicios (red externa compartida)"]
        O[Orchestrator :8000]
        E[Extractor :80]
        P[Persistence :8000]
        F[Frontend :80]
    end

    C -->|HTTP/HTTPS| T80
    C -->|HTTPS| T443
    T80 -->|Redirección| T443
    T443 -->|Consul Catalog| O
    T443 -->|Consul Catalog| E
    T443 -->|Consul Catalog| F
    T443 -.->|TCP SNI| P

    O -->|HTTP directo| P
    O -->|HTTP directo| E
    P -->|MongoDB driver| mongodb[(MongoDB :27017)]

    O <-->|Registro / Check / Deregistro| CCAT[Consul Catalog]
    E <-->|Registro / Check / Deregistro| CCAT
    P <-->|Registro / Check / Deregistro| CCAT
    F <-->|Registro / Check / Deregistro| CCAT

    style Traefik fill:#008FFF,stroke:#333,stroke-width:2px
    style Consul fill:#000000,stroke:#333,stroke-width:2px,color:#FFF
    style Backend fill:#BBB,stroke:#333,stroke-width:2px
```

## Puertos internos

| Puerto | Protocolo | Uso |
|--------|-----------|-----|
| 8000 | TCP | HTTP API del Orquestador |

## Variables de entorno

| Variable | Descripción | Valor por defecto | Secreto |
|----------|-------------|-------------------|---------|
| `EXTRACTOR_SERVICE_URL` | URL base del microservicio Extractor | `http://extractor` | No |
| `PERSISTENCE_SERVICE_URL` | URL base del microservicio Persistence | `http://persistence:8000` | No |
| `LOG_LEVEL` | Nivel de logging | `INFO` | No |
| `EXTRACTOR_TIMEOUT_SECONDS` | Timeout cliente Extractor | `30.0` | No |
| `PERSISTENCE_TIMEOUT_SECONDS` | Timeout cliente Persistence | `5.0` | No |
| `HEALTH_TIMEOUT_SECONDS` | Timeout clientes health check | `2.0` | No |
| `INTERNAL_CONTROL_TOKEN` | Token para endpoints de control internos | *ninguno* | Sí |
| `CONSUL_HTTP_ADDR` | Dirección HTTP de Consul | `consul:8500` | No |
| `CONSUL_HTTP_TOKEN` | Token para registro en Consul | (vacío) | Sí |
| `SERVICE_NAME` | Nombre del servicio en Consul | `orchestrator` | No |
| `SERVICE_PORT` | Puerto interno del contenedor | `8000` | No |
