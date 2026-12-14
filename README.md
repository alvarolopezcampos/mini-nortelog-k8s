# mini-nortelog-k8s

[![CI](https://github.com/alvarolopezcampos/mini-nortelog-k8s/actions/workflows/ci.yml/badge.svg)](https://github.com/alvarolopezcampos/mini-nortelog-k8s/actions/workflows/ci.yml)

Despliegue de los servicios de **NorteLog**, una empresa de logística ficticia, en un clúster local de Kubernetes creado con **k3d** sobre Ubuntu en WSL2. Todo está definido como código: el clúster, los manifiestos, el ciclo de vida (`Makefile`) y la integración continua, que despliega el proyecto en un clúster limpio en cada push.

> **In English:** Infrastructure-as-code deployment of a fictional logistics company on a local Kubernetes cluster (k3d/K3s on WSL2).
> It runs a web site, a load-balanced tracking service, PostgreSQL with persistent storage and Adminer behind a Traefik Ingress.
> A GitHub Actions pipeline lints, validates, scans for secrets and deploys everything to a fresh k3d cluster on every push.

---

## 1. Arquitectura

### Nivel 1: exterior (Windows, WSL y contenedores de k3d)

```mermaid
flowchart LR
    subgraph WIN["Windows"]
        NAV["Navegador<br/>*.nortelog.localhost:8080"]
        subgraph WSL["WSL2 · Ubuntu 24.04"]
            KC["kubectl · make · k3d"]
            subgraph DOCKER["Docker · red k3d-mini-nortelog"]
                LB["k3d-mini-nortelog-serverlb<br/>loadbalancer :80"]
                S0["server-0<br/>control-plane"]
                A0["agent-0"]
                A1["agent-1"]
            end
        end
    end
    NAV -- "localhost:8080" --> LB
    KC -- "API :6443" --> LB
    LB --> S0
    LB --> A0
    LB --> A1
```

El puerto 8080 de WSL está conectado al puerto 80 del loadbalancer de k3d. WSL lo reenvía a Windows, y los navegadores resuelven cualquier nombre terminado en `.localhost` al propio equipo.

### Nivel 2: interior del clúster (namespace `mini-nortelog`)

```mermaid
flowchart TB
    ING["Ingress nortelog<br/>Traefik de K3s"]

    ING -- "web.nortelog.localhost" --> SW["Service web"]
    ING -- "envios.nortelog.localhost" --> SE["Service envios"]
    ING -- "adminer.nortelog.localhost" --> SA["Service adminer"]

    SW --> DW["Deployment web<br/>nginx 1.27.3 · 2 réplicas"]
    SE --> DE["Deployment envios<br/>whoami v1.10.3 · 3 réplicas<br/>readiness y liveness"]
    SA --> DA["Deployment adminer<br/>adminer 4.8.1 · 1 réplica"]

    CM[("ConfigMap web-index<br/>index.html")] -.-> DW
    DA -- "host: postgres" --> SP["Service postgres :5432"]
    SP --> DP["Deployment postgres<br/>postgres 16.6 · 1 réplica"]
    SEC[("Secret postgres-secret<br/>creado desde .env")] -.-> DP
    PVC[("PVC postgres-data<br/>1 GiB · local-path")] -.-> DP
```

## 2. Tecnologías

| Herramienta | Para qué se usa |
|---|---|
| **Docker** | Ejecuta los nodos del clúster como contenedores. |
| **k3d** | Crea y gestiona el clúster K3s dentro de Docker desde `k3d/cluster.yaml`. |
| **K3s** | Distribución ligera de Kubernetes (v1.31.5-k3s1, versión fijada). |
| **Traefik** | Ingress Controller incluido en K3s; enruta por nombre de host. |
| **local-path-provisioner** | StorageClass de K3s que crea los volúmenes en el disco del nodo. |
| **nginx** | Sirve la web corporativa; su `index.html` viene de un ConfigMap. |
| **traefik/whoami** | Simula el servicio de envíos y responde con el nombre del Pod. |
| **PostgreSQL** | Base de datos con almacenamiento persistente. |
| **Adminer** | Administración web de PostgreSQL. |
| **Kustomize** | Agrupa los manifiestos (`kubectl apply -k`). |
| **Make** | Automatiza el ciclo de vida del entorno. |
| **GitHub Actions** | CI: yamllint, kubeconform, gitleaks y despliegue real en k3d. |

## 3. Requisitos previos

Probado en **Windows con WSL2 y Ubuntu 24.04**.

| Herramienta | Versión probada |
|---|---|
| Docker | 29.1.3 |
| k3d | v5.9.0 |
| kubectl | v1.37.3 (Kustomize v5.8.1) |
| make, curl, git | las de Ubuntu 24.04 |

**Memoria:** el clúster completo (3 nodos y todos los servicios) ocupa unos 1,5 GB. Se recomienda dar al menos **4 GB** de RAM a WSL. Con `make stop` se libera la memoria sin borrar el clúster.

## 4. Cómo levantarlo

```bash
git clone https://github.com/alvarolopezcampos/mini-nortelog-k8s.git
cd mini-nortelog-k8s
cp .env.example .env        # cambia las credenciales si quieres
make cluster secret deploy test
```

Abre en el navegador de Windows:

- Web: http://web.nortelog.localhost:8080
- Envíos: http://envios.nortelog.localhost:8080
- Adminer: http://adminer.nortelog.localhost:8080 (sistema *PostgreSQL*, servidor `postgres`, usuario y contraseña del `.env`)

Objetivos del `Makefile`:

| Objetivo | Qué hace |
|---|---|
| `make cluster` | Crea el clúster desde `k3d/cluster.yaml` y espera a los nodos. |
| `make secret` | Crea el Secret de PostgreSQL a partir del `.env`. |
| `make deploy` | Despliega con `kubectl apply -k k8s/` y espera a cada Deployment. |
| `make test` | Comprueba con `curl` que las 3 URLs responden 200. |
| `make images` | Descarga las imágenes y las importa al clúster con `k3d image import`. |
| `make stop` / `make start` | Para y arranca el clúster sin borrarlo. |
| `make destroy` | Borra el clúster. |
| `make status` | Muestra nodos, Pods, Services, Ingress y PVC. |

Reconstruir todo desde cero tarda **1 min 14 s** (prueba 7). El procedimiento paso a paso y la resolución de problemas están en el runbook [RB-01](runbooks/RB-01-despliegue-desde-cero.md).

## 5. Estructura del repositorio

```text
mini-nortelog-k8s/
├── README.md
├── LICENSE                     # MIT
├── .gitignore                  # .env, kubeconfig
├── .gitattributes              # finales de línea LF
├── .env.example                # credenciales de ejemplo
├── .yamllint.yml
├── Makefile
├── k3d/
│   └── cluster.yaml            # 1 server, 2 agents, 8080:80, K3s fijado
├── k8s/
│   ├── kustomization.yaml
│   ├── namespace.yaml
│   ├── ingress.yaml
│   ├── web/                    # configmap, deployment, service
│   ├── envios/                 # deployment, service
│   ├── postgres/               # deployment, service, pvc (el Secret NO)
│   └── adminer/                # deployment, service
├── docs/
│   ├── pruebas.md
│   ├── img/                    # capturas de las pruebas
│   └── adr/
│       └── 001-k3d.md
├── runbooks/
│   └── RB-01-despliegue-desde-cero.md
└── .github/
    └── workflows/
        └── ci.yml
```

Decisión de arquitectura: [ADR 001: por qué k3d](docs/adr/001-k3d.md).

## 6. Pruebas realizadas

Las 7 pruebas están documentadas con comandos, capturas y conclusiones en [docs/pruebas.md](docs/pruebas.md).

| # | Prueba | Resultado |
|---|---|---|
| 1 | Autorreparación | Pod de web recreado en 11 s |
| 2 | Reparto de carga | 9 peticiones repartidas 3/3/3 entre los Pods de envios |
| 3 | Escalado | envios 3 → 5 → 2 réplicas |
| 4 | Actualización y vuelta atrás | whoami v1.10.3 → v1.11.0 → v1.10.3 con `rollout undo` |
| 5 | Caída de un nodo | web y envios sin caída; adminer (1 réplica) caído ~1,5 min; recreación en otro nodo a los ~5 min |
| 6 | Persistencia | Sobrevive a borrar el Pod y a `stop/start`; se pierde con `destroy` |
| 7 | Reconstrucción total | 1 min 14 s hasta las 3 URLs funcionando |

## 7. Seguridad: ningún secreto en Git

- Las credenciales reales están en `.env`, excluido en `.gitignore`. En el repositorio solo está `.env.example`.
- El Secret se crea con `kubectl create secret generic --from-env-file=.env`; no hay ningún YAML de Secret en Git.
- El `.gitignore` excluye también cualquier kubeconfig.
- La pipeline ejecuta **gitleaks** en cada push para detectar secretos en el historial.

## 8. Limitaciones

Es un entorno de laboratorio, no de producción:

- **k3d:** el clúster vive dentro de Docker en un solo equipo. Si cae el equipo, cae todo; los "nodos" no son máquinas independientes.
- **local-path:** los datos están en el disco del contenedor del nodo. Sobreviven a borrar el Pod y a parar el clúster, pero se pierden con `make destroy`, y el Pod de PostgreSQL no puede moverse a otro nodo.
- **PostgreSQL con una réplica:** sin alta disponibilidad, réplicas ni copias de seguridad.
- **Adminer con una réplica:** es un punto único de fallo (prueba 5).
- **Sin TLS:** el Ingress sirve HTTP en el puerto 8080.
- **Secret en base64:** los Secrets de Kubernetes no van cifrados por defecto.
- **Recuperación ante caída de nodo:** los Pods tardan unos 5 min en moverse (tolerancia por defecto) y no se reequilibran al volver el nodo.

## 9. Lo que he aprendido

Kubernetes trabaja por estado deseado: no se le dice qué hacer, sino cómo debe quedar, y los controladores corrigen las diferencias. He visto que las réplicas repartidas en varios nodos dan alta disponibilidad real, y que un servicio con una sola réplica o con almacenamiento local es un punto débil. También he aprendido a separar los secretos del código, a validar los manifiestos antes de desplegarlos y a probar el despliegue en un clúster limpio con CI.

**Qué mejoraría:** usaría un almacenamiento en red (Longhorn) o un volumen del host para la base de datos, añadiría copias con `pg_dump` y `topologySpreadConstraints`, cifraría los secretos con Sealed Secrets o SOPS, añadiría TLS con cert-manager, y pasaría a un despliegue GitOps con Argo CD.

## 10. Autor y licencia

**Álvaro López Campos**, estudiante de 2º de ASIR (Administración de Sistemas Informáticos en Red).

Proyecto formativo. **NorteLog es una empresa ficticia** creada para este ejercicio.

Distribuido bajo la licencia [MIT](LICENSE).
