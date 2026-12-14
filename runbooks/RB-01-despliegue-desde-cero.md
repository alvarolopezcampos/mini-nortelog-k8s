# RB-01: despliegue desde cero

| Campo | Valor |
|---|---|
| Objetivo | Tener las 3 URLs de NorteLog funcionando a partir de un equipo sin clúster |
| Tiempo estimado | 2 min (1 min 14 s medido en la prueba 7, con las imágenes ya descargadas) |
| Entorno | Ubuntu 24.04 en WSL2 con Docker, k3d y kubectl |
| Última revisión | 2026-12-14 |

## 1. Requisitos previos

Comprueba que las herramientas están instaladas y Docker funciona:

```bash
docker --version         # probado con 29.1.3
k3d version              # probado con v5.9.0
kubectl version --client # probado con v1.37.3
make --version
docker info > /dev/null && echo "Docker OK"
```

Comprueba que el puerto 8080 está libre:

```bash
ss -ltn | grep ':8080 ' || echo "Puerto 8080 libre"
```

## 2. Obtener el código y preparar las credenciales

```bash
git clone https://github.com/alvarolopezcampos/mini-nortelog-k8s.git
cd mini-nortelog-k8s
cp .env.example .env
```

Edita `.env` y cambia `POSTGRES_PASSWORD`. El fichero está en `.gitignore`: **nunca se sube al repositorio**.

## 3. Desplegar

```bash
make cluster secret deploy test
```

| Paso | Qué hace | Salida esperada |
|---|---|---|
| `make cluster` | Crea el clúster desde `k3d/cluster.yaml` y espera a los nodos | `condition met` en los 3 nodos |
| `make secret` | Crea el namespace y el Secret `postgres-secret` desde `.env` | `secret/postgres-secret created` |
| `make deploy` | Aplica `k8s/` con Kustomize y espera los 4 Deployments | `successfully rolled out` ×4 |
| `make test` | Pide las 3 URLs con curl | `OK ... (200)` ×3 |

## 4. Verificar

```bash
make status
```

Debe mostrar 3 nodos `Ready`, 7 Pods `1/1 Running` (2 web, 3 envios, 1 postgres y 1 adminer) y el PVC `postgres-data` en `Bound`.

Desde el navegador de Windows:

- http://web.nortelog.localhost:8080
- http://envios.nortelog.localhost:8080
- http://adminer.nortelog.localhost:8080 (sistema *PostgreSQL*, servidor `postgres`, usuario, contraseña y base de datos del `.env`)

## 5. Operación diaria

| Tarea | Comando |
|---|---|
| Liberar memoria sin perder datos | `make stop` |
| Volver a arrancar | `make start` |
| Trabajar sin depender de Docker Hub | `make images` |
| Borrar todo (se pierden los datos de PostgreSQL) | `make destroy` |

## 6. Resolución de problemas

| Síntoma | Causa | Solución |
|---|---|---|
| `make secret` dice `Falta .env` | No se ha copiado el fichero de ejemplo | `cp .env.example .env` |
| Pod de postgres en `CreateContainerConfigError` (`couldn't find key POSTGRES_USER`) | El `.env` estaba vacío cuando se creó el Secret | Rellena `.env`, ejecuta `make secret` y `kubectl rollout restart deployment/postgres -n mini-nortelog` |
| `k3d cluster create` falla con `port is already allocated` | Otro proceso usa el 8080 | Libera el puerto o cambia `8080:80` en `k3d/cluster.yaml` |
| `make cluster` dice que el clúster ya existe | Quedó uno de una ejecución anterior | `make destroy` y vuelve a empezar |
| Tras `make start`, `kubectl exec` da `x509: certificate is valid for ..., not ...` | Docker asignó IPs nuevas a los nodos | Espera 30–60 s y repite; es transitorio |
| `make test` da `FALLO ... (404)` | El Ingress aún no tiene endpoints listos | Espera unos segundos y repite `make test`; revisa `kubectl get pods -n mini-nortelog` |
| Pods en `ImagePullBackOff` | Sin acceso a Docker Hub o límite de descargas | `make images` para importarlas al clúster |
| El navegador no resuelve `*.nortelog.localhost` | Navegador o DNS que no trata `.localhost` como local | Usa `curl -H "Host: web.nortelog.localhost" http://localhost:8080` o añade los nombres al fichero `hosts` de Windows |

## 7. Vuelta atrás

Si el despliegue queda a medias, se vuelve al estado limpio y se repite:

```bash
make destroy
make cluster secret deploy test
```
