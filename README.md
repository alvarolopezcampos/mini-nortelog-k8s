# mini-nortelog-k8s

[![CI](https://github.com/alvarolopezcampos/mini-nortelog-k8s/actions/workflows/ci.yml/badge.svg)](https://github.com/alvarolopezcampos/mini-nortelog-k8s/actions/workflows/ci.yml)

Despliegue de los servicios de **NorteLog**, una empresa de logística ficticia, en un clúster local de Kubernetes creado con **k3d** sobre Ubuntu en WSL2. Todo es declarativo y se levanta con un solo comando.

> **In English:** A small logistics company's services (web, shipment tracking, PostgreSQL and Adminer) running on a local 3-node Kubernetes cluster built with k3d.
> Everything is declarative (Kustomize), secrets never reach Git, and a Makefile drives the whole lifecycle.
> A GitHub Actions pipeline lints, scans for secrets and deploys the stack to a fresh k3d cluster on every push.

## Arquitectura

### Exterior: de Windows a los nodos

```mermaid
flowchart LR
  subgraph WIN[Windows]
    NAV[Navegador<br/>*.nortelog.localhost:8080]
  end
  subgraph WSL[WSL2 - Ubuntu]
    subgraph DOCKER[Docker]
      LB[k3d-mini-nortelog-serverlb<br/>loadbalancer 8080 a 80]
      S0[server-0<br/>plano de control + Traefik]
      A0[agent-0]
      A1[agent-1]
    end
  end
  NAV -->|localhost:8080| LB
  LB --> S0
  LB --> A0
  LB --> A1
```

El navegador resuelve cualquier `*.localhost` a la propia máquina; WSL reenvía el puerto 8080 a Windows y k3d lo conecta con el puerto 80 de su loadbalancer, que lo pasa a Traefik.

### Interior del clúster: namespace mini-nortelog

```mermaid
flowchart TB
  ING[Ingress nortelog<br/>Traefik de K3s]
  ING -->|web.nortelog.localhost| SW[Service web :80]
  ING -->|envios.nortelog.localhost| SE[Service envios :80]
  ING -->|adminer.nortelog.localhost| SA[Service adminer :8080]
  SW --> DW[Deployment web<br/>2 Pods nginx]
  SE --> DE[Deployment envios<br/>3 Pods whoami]
  SA --> DA[Deployment adminer<br/>1 Pod]
  DA -->|postgres:5432| SP[Service postgres :5432]
  SP --> DP[Deployment postgres<br/>1 Pod]
  CM[(ConfigMap web-index)] -.->|index.html| DW
  SEC[(Secret postgres-secret)] -.->|credenciales| DP
  PVC[(PVC postgres-data<br/>1Gi local-path)] -.->|datos| DP
```

## Tecnologías

| Herramienta    | Para qué se usa                                                              |
| -------------- | ---------------------------------------------------------------------------- |
| k3d            | Crea el clúster K3s en contenedores Docker, definido en `k3d/cluster.yaml`   |
| K3s            | Distribución ligera de Kubernetes; trae Traefik y la StorageClass local-path |
| Traefik        | Controlador de Ingress: enruta por nombre de host a cada Service             |
| Kustomize      | Agrupa todos los manifiestos y aplica el namespace (`kubectl apply -k`)      |
| nginx          | Web corporativa, con el `index.html` servido desde un ConfigMap              |
| traefik/whoami | Simula el seguimiento de envíos y muestra qué Pod atiende cada petición      |
| PostgreSQL     | Base de datos con volumen persistente y credenciales en un Secret            |
| Adminer        | Administración web de PostgreSQL                                             |
| GNU Make       | Automatiza el ciclo de vida: crear, desplegar, probar, parar y borrar        |
| GitHub Actions | CI: yamllint, kubeconform, gitleaks y despliegue real en k3d                 |

## Requisitos previos

Probado en **Windows 11 con WSL2 y Ubuntu**. El clúster usa unos 2 GB de RAM; se recomienda asignar al menos 4 GB a WSL.

```bash
docker --version
k3d version
kubectl version --client
```

| Herramienta                | Versión probada |
| -------------------------- | --------------- |
| Docker                     | x.y.z           |
| k3d                        | v5.x.y          |
| kubectl                    | v1.31.x         |
| K3s (fijada en el clúster) | v1.31.5-k3s1    |

También hacen falta `make`, `git` y `curl`.

## Cómo levantarlo

```bash
git clone https://github.com/alvarolopezcampos/mini-nortelog-k8s.git
cd mini-nortelog-k8s
cp .env.example .env          # cambia la contraseña
make cluster secret deploy test
```

Después, desde el navegador de Windows:

| Servicio | URL                                    |
| -------- | -------------------------------------- |
| Web      | http://web.nortelog.localhost:8080     |
| Envíos   | http://envios.nortelog.localhost:8080  |
| Adminer  | http://adminer.nortelog.localhost:8080 |

| Comando                    | Qué hace                                       |
| -------------------------- | ---------------------------------------------- |
| `make cluster`             | Crea el clúster desde `k3d/cluster.yaml`       |
| `make secret`              | Crea el Secret de PostgreSQL desde `.env`      |
| `make deploy`              | Aplica `k8s/` y espera a que todo esté listo   |
| `make test`                | Comprueba que las 3 URLs responden             |
| `make images`              | Descarga las imágenes y las importa al clúster |
| `make stop` / `make start` | Para y arranca el clúster sin borrarlo         |
| `make destroy`             | Borra el clúster                               |

Paso a paso y solución de problemas: [runbooks/RB-01-despliegue-desde-cero.md](runbooks/RB-01-despliegue-desde-cero.md).

## Estructura del repositorio

```
mini-nortelog-k8s/
├── Makefile                 # ciclo de vida completo
├── .env.example             # credenciales de ejemplo (.env no se sube)
├── k3d/cluster.yaml         # definición del clúster
├── k8s/
│   ├── kustomization.yaml
│   ├── namespace.yaml
│   ├── ingress.yaml
│   ├── web/                 # ConfigMap, Deployment, Service
│   ├── envios/              # Deployment con sondas, Service
│   ├── postgres/            # PVC, Deployment, Service (el Secret no)
│   └── adminer/             # Deployment, Service
├── docs/
│   ├── pruebas.md
│   └── adr/001-k3d.md
├── runbooks/RB-01-despliegue-desde-cero.md
└── .github/workflows/ci.yml
```

## Pruebas realizadas

| #   | Prueba                       | Resultado                                                                  |
| --- | ---------------------------- | -------------------------------------------------------------------------- |
| 1   | Autorreparación              | Al borrar un Pod de la web, el Deployment crea otro en segundos            |
| 2   | Reparto de carga             | Las peticiones a Envíos las atienden Pods distintos                        |
| 3   | Escalado                     | Envíos pasa de 3 a 5 réplicas y baja a 2 sin cortes                        |
| 4   | Actualización y vuelta atrás | RollingUpdate sin corte y `rollout undo` a la versión anterior             |
| 5   | Caída de un nodo             | Lo replicado sigue respondiendo; PostgreSQL depende del nodo de su volumen |
| 6   | Persistencia                 | Los datos sobreviven al borrado del Pod y a stop/start, pero no a destroy  |
| 7   | Reconstrucción total         | De cero a las 3 URLs en \_\_\_ segundos                                    |

Comandos, salidas y explicaciones en [docs/pruebas.md](docs/pruebas.md).

## Limitaciones

Este proyecto no es de producción, y es a propósito:

- **k3d:** los nodos son contenedores en una sola máquina y hay un solo server, así que no hay alta disponibilidad real. Ver [ADR 001](docs/adr/001-k3d.md).
- **local-path:** los datos quedan en el disco del nodo, dentro de su contenedor. No siguen al Pod a otro nodo y se pierden al borrar el clúster.
- **PostgreSQL con una réplica:** sin replicación ni copias de seguridad. En producción se usaría un operador (CloudNativePG) o una base de datos gestionada.
- **Secret de Kubernetes:** solo está codificado en base64. En producción se usarían Sealed Secrets, External Secrets o un gestor como Vault.
- **Sin TLS ni DNS reales:** el acceso es HTTP por `*.localhost`.
- **Sin monitorización:** no hay métricas ni alertas (Prometheus, Grafana).

## Lo que he aprendido

- A definir un clúster como código y reconstruirlo idéntico en minutos, en mi equipo y en GitHub Actions.
- Que Kubernetes repara y reparte solo lo que tiene réplicas, y que el almacenamiento local ata un Pod a un nodo.
- A separar configuración (ConfigMap) y credenciales (Secret) del código, sin dejar secretos en el historial de Git.
- A trabajar con issues, ramas, Pull Requests, Conventional Commits y releases, con la pipeline como control de calidad.

**Qué mejoraría:** añadir NetworkPolicies, Sealed Secrets, copias de seguridad de PostgreSQL, TLS con cert-manager y monitorización con Prometheus y Grafana.

## Autor y licencia

**Álvaro López Campos**, estudiante de 2º de ASIR. [GitHub](https://github.com/alvarolopezcampos)

Publicado bajo licencia [MIT](LICENSE).

> Proyecto formativo. NorteLog es una empresa ficticia; no hay datos ni servicios reales.
