# mini-nortelog-k8s

Entorno local de aprendizaje para desplegar la web corporativa de Nortelog y un
microservicio de seguimiento sobre Kubernetes con k3d.

## Requisitos

- Docker
- k3d, kubectl y Make
- Python 3.11 o posterior (para ejecutar las pruebas)

## Crear el clúster y desplegar

```sh
make cluster-up
export DB_USER=nortelog
export DB_NAME=nortelog
export DB_PASSWORD='cambia-esta-clave'
make up
```

`make up` construye la imagen local del microservicio, la importa en k3d,
crea/actualiza el Secret de PostgreSQL y aplica los recursos de Kubernetes.
Los valores de credenciales solo se pasan en el entorno; no se guardan en el
repositorio.

Añade `127.0.0.1 nortelog.local adminer.nortelog.local` al archivo `hosts` de
tu sistema. La aplicación queda disponible en:

- Web: <http://nortelog.local:8080>
- API: <http://nortelog.local:8080/api/shipments/NL-1001>
- Adminer: <http://adminer.nortelog.local:8080>

El clúster expone HTTP y HTTPS en los puertos locales 8080 y 8443. Traefik es
el Ingress Controller incluido por k3s.

## Comprobaciones y operación

```sh
make test                 # pruebas unitarias del microservicio
make status               # pods, servicios e Ingress
make logs                 # logs del microservicio
make resilience           # instrucciones de comprobación manual
make cluster-down         # elimina el clúster y sus datos locales
```

Consulta [`docs/runbook.md`](docs/runbook.md) para diagnóstico, pruebas de
resiliencia y recuperación de PostgreSQL. La decisión de usar k3d se describe
en [`docs/adr/ADR-001-k3d.md`](docs/adr/ADR-001-k3d.md).

Este entorno es para desarrollo local: el Ingress HTTP y Adminer no deben
exponerse a redes no confiables.
