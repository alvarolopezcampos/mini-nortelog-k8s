# Pruebas de mini-nortelog-k8s

Este documento recoge las 7 pruebas del proyecto. Cada una indica qué se comprueba, los comandos usados, las capturas de la salida y la conclusión.

**Entorno de las pruebas**

| Elemento | Valor |
|---|---|
| Sistema | Windows + WSL2 con Ubuntu 24.04 |
| Docker | 29.1.3 |
| k3d | v5.9.0 |
| kubectl | v1.37.3 (Kustomize v5.8.1) |
| K3s (fijada en `k3d/cluster.yaml`) | v1.31.5-k3s1 |
| Clúster | `mini-nortelog`: 1 server, 2 agents, puerto 8080 → 80 del loadbalancer |

Las capturas están en [`docs/img/`](img/).

## Índice

1. [Autorreparación](#prueba-1-autorreparación)
2. [Reparto de carga](#prueba-2-reparto-de-carga)
3. [Escalado](#prueba-3-escalado)
4. [Actualización y vuelta atrás](#prueba-4-actualización-y-vuelta-atrás)
5. [Caída de un nodo](#prueba-5-caída-de-un-nodo)
6. [Persistencia en tres niveles](#prueba-6-persistencia-en-tres-niveles)
7. [Reconstrucción total](#prueba-7-reconstrucción-total)
8. [Resumen](#resumen)

---

## Prueba 1: autorreparación

**Objetivo:** borrar un Pod de la web y comprobar que el Deployment crea otro para mantener las 2 réplicas declaradas.

**Comandos**

```bash
kubectl get pods -n mini-nortelog -l app=web
kubectl delete $(kubectl get pod -n mini-nortelog -l app=web -o name | head -1) -n mini-nortelog
kubectl get pods -n mini-nortelog -l app=web -w
```

**Evidencias**

![Pods de web antes y después de borrar uno](img/p1-autorreparacion.png)

**Resultado:** se borra el Pod `web-...-hqdfv`. El ReplicaSet detecta que solo queda 1 réplica de las 2 declaradas y crea `web-...-rvgc8`. El Pod nuevo está `Running` a los 6 s y `1/1 Ready` a los 11 s. La web no deja de responder, porque la otra réplica sigue atendiendo durante ese tiempo.

**Conclusión:** Kubernetes funciona por estado deseado. No se le dice "arranca un Pod", sino "quiero 2 réplicas", y el controlador corrige cualquier diferencia sin intervención manual.

---

## Prueba 2: reparto de carga

**Objetivo:** comprobar que varias peticiones a Envíos son atendidas por Pods distintos.

**Comandos**

```bash
for i in $(seq 1 9); do
  curl -s -H "Host: envios.nortelog.localhost" http://localhost:8080 | grep Hostname
done
```

**Evidencias**

![9 peticiones a Envíos y el Pod que responde a cada una](img/p2-reparto-carga.png)

**Resultado:** las 9 peticiones se reparten entre las 3 réplicas, 3 cada una, en orden rotatorio (`gzqvk`, `7rrb6`, `qphns` y vuelta a empezar). `traefik/whoami` devuelve en `Hostname` el nombre del Pod que atiende.

**Conclusión:** el Ingress (Traefik) recibe la petición por el nombre de host y la envía a los endpoints del Service `envios`, repartiéndola por turnos (round-robin) entre los Pods `Ready`. Añadir réplicas aumenta la capacidad sin cambiar nada en el cliente.

---

## Prueba 3: escalado

**Objetivo:** subir Envíos de 3 a 5 réplicas y bajarlo a 2.

**Comandos**

```bash
kubectl scale deployment envios -n mini-nortelog --replicas=5
kubectl rollout status deployment envios -n mini-nortelog
kubectl get pods -n mini-nortelog -l app=envios -o wide

kubectl scale deployment envios -n mini-nortelog --replicas=2
kubectl get pods -n mini-nortelog -l app=envios -o wide

# Volver al estado declarado en Git (3 réplicas)
kubectl apply -k k8s/
```

**Evidencias**

![Escalado de 3 a 5 réplicas](img/p3-escalado-5.png)
![Escalado de 5 a 2 réplicas](img/p3-escalado-2.png)

**Resultado:**

- De 3 a 5: aparecen 2 Pods nuevos y el planificador reparte las 5 réplicas entre `server-0`, `agent-0` y `agent-1`.
- De 5 a 2: Kubernetes termina 3 Pods y conserva los 2 más antiguos.
- `kubectl apply -k k8s/` devuelve el Deployment a las 3 réplicas del manifiesto.

**Conclusión:** escalar es cambiar un número; el Deployment crea o elimina Pods hasta cumplirlo. `kubectl scale` es un cambio imperativo que no queda en Git: la fuente de verdad sigue siendo el manifiesto, y el siguiente `apply` lo restaura. En producción el escalado se haría con un HorizontalPodAutoscaler o cambiando `replicas` en el repositorio.

---

## Prueba 4: actualización y vuelta atrás

**Objetivo:** cambiar la versión de Envíos, seguir el despliegue con `kubectl rollout status` y volver atrás con `kubectl rollout undo`.

**Comandos**

```bash
kubectl apply -k k8s/                         # parte del estado de Git: v1.10.3, 3 réplicas
kubectl set image deployment/envios -n mini-nortelog whoami=traefik/whoami:v1.11.0
kubectl rollout status deployment envios -n mini-nortelog
kubectl rollout history deployment envios -n mini-nortelog
kubectl get deployment envios -n mini-nortelog -o jsonpath='{.spec.template.spec.containers[0].image}{"\n"}'

kubectl rollout undo deployment envios -n mini-nortelog
kubectl rollout status deployment envios -n mini-nortelog
kubectl rollout history deployment envios -n mini-nortelog
kubectl get deployment envios -n mini-nortelog -o jsonpath='{.spec.template.spec.containers[0].image}{"\n"}'
```

**Evidencias**

![Actualización a v1.11.0 seguida con rollout status](img/p4-actualizacion.png)
![rollout undo y vuelta a v1.10.3](img/p4-vuelta-atras.png)

**Resultado:**

- La imagen pasa de `traefik/whoami:v1.10.3` a `v1.11.0` con una actualización progresiva (RollingUpdate): se crean Pods nuevos y se retiran los antiguos poco a poco, sin dejar el servicio sin réplicas.
- `rollout history` muestra una revisión nueva.
- `rollout undo` vuelve a `v1.10.3` con 3 Pods `Running`. El historial muestra las revisiones 2 y 3: la vuelta atrás se registra como una revisión más, no borra la anterior.

**Conclusión:** cada cambio en la plantilla del Pod crea un ReplicaSet nuevo y Kubernetes guarda los anteriores, así que volver a una versión que funcionaba es inmediato. Como en la prueba 3, `set image` es un cambio fuera de Git: en un flujo real la versión se cambiaría en el manifiesto y pasaría por la pipeline.

---

## Prueba 5: caída de un nodo

**Objetivo:** parar un agent y observar qué servicios siguen respondiendo, qué se recupera solo y cuánto tarda.

**Preparación:** se para `k3d-mini-nortelog-agent-0`, que tiene 1 réplica de web, 1 de envios y la única réplica de adminer. PostgreSQL está en `agent-1`, porque su volumen `local-path` está ligado a ese nodo (`nodeAffinity` del PV).

**Comandos**

```bash
# Terminal 1: vigilancia de los 3 servicios cada 5 s
while true; do for h in web envios adminer; do printf "%s %-8s %s\n" "$(date +%T)" "$h" \
  "$(curl -s -o /dev/null -w '%{http_code}' --max-time 3 -H "Host: $h.nortelog.localhost" http://localhost:8080)"; \
  done; sleep 5; done | tee /tmp/t1.log

# Terminal 2
kubectl get pods -n mini-nortelog -o wide
k3d node stop k3d-mini-nortelog-agent-0
kubectl get nodes -w
kubectl get pods -n mini-nortelog -o wide
k3d node start k3d-mini-nortelog-agent-0
grep -v ' 200$' /tmp/t1.log
```

**Evidencias**

![Estado antes de la caída](img/p5-a-antes.png)
![Parada del nodo y paso a NotReady](img/p5-b-notready.png)
![Pods recreados en otros nodos tras 5 min](img/p5-c-recreacion.png)
![Nodo arrancado y todo en Running](img/p5-d-recuperado.png)
![Peticiones que no devolvieron 200](img/p5-e-fallos.png)

**Cronología**

| Hecho | Hora |
|---|---|
| `k3d node stop agent-0` | 16:14:59 |
| `agent-0` pasa a `NotReady` | 16:15:38 |
| Fallos sueltos en web y envios (`000`) | 16:15:02 – 16:15:24 |
| adminer sin servicio (`000` y después `404`) | 16:15:05 – 16:16:33 |
| `k3d node start agent-0` | 16:16:23 |
| Los 3 nodos `Ready` y todos los Pods `1/1 Running` | 16:17:22 |

**Resultado por servicio**

- **web (2 réplicas) y envios (3 réplicas):** siguen respondiendo. Solo fallan 3 peticiones sueltas en los primeros 25 s. En ese tiempo Kubernetes aún no sabe que el nodo ha caído y el Service sigue mandando tráfico a los Pods de `agent-0`. Desde que el nodo pasa a `NotReady`, sus Pods salen de los endpoints y todo el tráfico va a las réplicas sanas.
- **adminer (1 réplica, en el nodo caído):** se cae del todo, durante 1 min 30 s en esta prueba. Primero devuelve `000`, porque la petición va al Pod muerto y agota el tiempo. Después devuelve `404`: Traefik ya no tiene ningún endpoint válido para ese Service. Vuelve cuando el nodo arranca y el Pod se reinicia en el mismo sitio.
- **PostgreSQL:** no se ve afectado, porque está en `agent-1`.

**Qué se recupera solo y cuánto tarda**

- Detectar la caída: unos 40 s (el nodo deja de enviar latidos y pasa a `NotReady`).
- Recrear los Pods en otros nodos: unos **5 min** más. Es la tolerancia por defecto a los taints `node.kubernetes.io/not-ready` y `unreachable` (`tolerationSeconds: 300`). En la primera ejecución, con el nodo parado más tiempo, los Pods de adminer, web y envios se recrearon en `server-0` y `agent-0` unos 6 min después de la parada (captura C), sin intervención manual.
- Al volver el nodo, sus Pods se reinician (`RESTARTS` sube) pero Kubernetes **no reequilibra**. Si ya se habían movido, el nodo vuelve vacío hasta el siguiente despliegue o un `kubectl rollout restart`.

**Conclusión:** los servicios con varias réplicas repartidas en nodos distintos aguantan la caída de un nodo con solo unos segundos de errores. Un servicio con una sola réplica (adminer) es un punto único de fallo, y puede estar caído hasta ~6 min, hasta que el Pod se recrea en otro nodo. PostgreSQL tiene un riesgo mayor: si cae el nodo donde está su volumen `local-path`, el Pod no puede moverse a otro nodo, porque el PV está atado a ese nodo con `nodeAffinity`. En producción esto se mitiga con más réplicas, `topologySpreadConstraints` o antiafinidad, tolerancias más cortas y almacenamiento en red (Longhorn, Ceph, EBS…).

---

## Prueba 6: persistencia en tres niveles

**Objetivo:** crear una tabla `envios` con 3 filas y comprobar si los datos sobreviven a (a) borrar el Pod de PostgreSQL, (b) `make stop` y `make start`, y (c) `make destroy` y `make cluster deploy`.

### Preparación: tabla y dónde se guardan los datos

```bash
kubectl exec deploy/postgres -n mini-nortelog -- sh -c 'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -c "
CREATE TABLE envios (id SERIAL PRIMARY KEY, destino TEXT, estado TEXT);
INSERT INTO envios (destino, estado) VALUES
  ('\''Bilbao'\'', '\''entregado'\''),
  ('\''Oviedo'\'', '\''en reparto'\''),
  ('\''Santander'\'', '\''en almacén'\'');
SELECT * FROM envios;"'

kubectl get pvc -n mini-nortelog
kubectl get pv -o yaml | grep -A4 -E 'local:|nodeAffinity'
docker exec k3d-mini-nortelog-agent-0 ls /var/lib/rancher/k3s/storage/
```

![Tabla envios con 3 filas](img/p6-tabla.png)
![PVC y directorio real en el nodo](img/p6-donde-datos.png)
![PV de tipo local con nodeAffinity](img/p6-pv.png)

El PVC `postgres-data` (1 GiB, `local-path`) está `Bound`. El PV es de tipo `local` con `nodeAffinity` al nodo `agent-0`, y los datos están en `/var/lib/rancher/k3s/storage/pvc-1f0cb474-..._mini-nortelog_postgres-data`. Esa ruta **no está en WSL**, sino dentro del contenedor de Docker que hace de nodo.

Comando de comprobación usado en los tres niveles:

```bash
kubectl exec deploy/postgres -n mini-nortelog -- sh -c 'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -c "SELECT * FROM envios;"'
```

### a) Borrar el Pod de PostgreSQL

```bash
kubectl delete pod -n mini-nortelog -l app=postgres
kubectl rollout status deployment postgres -n mini-nortelog
# SELECT * FROM envios;
```

![SELECT tras borrar el Pod](img/p6-a-borrar-pod.png)

**Resultado: los datos sobreviven (3 filas).** El Pod es efímero, pero el volumen no pertenece al Pod sino al PVC. El Deployment crea un Pod nuevo, que se planifica en el mismo nodo por la `nodeAffinity` del PV y monta el mismo directorio.

### b) `make stop` y `make start`

```bash
make stop
docker ps -a --filter name=k3d-mini-nortelog
make start
# SELECT * FROM envios;
```

![make stop y make start](img/p6-b-stop-start.png)
![SELECT tras arrancar el clúster](img/p6-b-select.png)

**Resultado: los datos sobreviven (3 filas).** `k3d cluster stop` para los contenedores de los nodos (`Exited`) pero no los borra, y su sistema de ficheros, con el directorio de `local-path`, se conserva. Al arrancar, los Pods se reinician (`RESTARTS 1`) y PostgreSQL vuelve a montar los mismos datos.

> Nota: justo después de `make start`, `kubectl exec` puede fallar con `x509: certificate is valid for ... 172.27.0.5, not 172.27.0.4`. Docker asigna IPs nuevas a los contenedores al arrancarlos y la API tarda unos segundos en actualizar la dirección del kubelet. Es transitorio: a los 30–60 s el `exec` funciona.

### c) `make destroy` y `make cluster secret deploy`

```bash
make destroy
docker ps -a --filter name=k3d-mini-nortelog
make cluster secret deploy test
# SELECT * FROM envios;
```

![make destroy, clúster recreado y SELECT: la tabla no existe](img/p6-c-destroy.png)

**Resultado: los datos se pierden.** `make destroy` elimina los contenedores de los nodos y sus volúmenes (`Deleting 1 attached volumes`); `docker ps -a` ya no muestra ningún contenedor del clúster. Al recrearlo, el PVC es nuevo, PostgreSQL arranca con una base vacía y la consulta devuelve `ERROR: relation "envios" does not exist`.

### Explicación

`local-path` guarda los datos en un directorio del nodo. En k3d los nodos son contenedores de Docker, así que ese directorio vive **dentro del contenedor**, no en WSL ni en Windows.

| Nivel | ¿Qué desaparece? | ¿Sobreviven los datos? |
|---|---|---|
| a) Borrar el Pod | Solo el Pod | Sí |
| b) `make stop` / `make start` | Nada; los contenedores se paran | Sí |
| c) `make destroy` | Los contenedores de los nodos y su sistema de ficheros | No |

**Conclusión:** el almacenamiento `local-path` es suficiente para un laboratorio, pero los datos dependen de la vida del nodo. Para que sobrevivan a la destrucción del clúster habría que montar un directorio del host en los nodos (`k3d cluster create --volume /ruta/host:/var/lib/rancher/k3s/storage@agent:*`), hacer copias de seguridad (`pg_dump`) o, en producción, usar almacenamiento en red o una base de datos gestionada.

---

## Prueba 7: reconstrucción total

**Objetivo:** partir de un clúster borrado y llegar a las 3 URLs funcionando, midiendo el tiempo.

**Comandos**

```bash
make destroy
docker ps -a --filter name=k3d-mini-nortelog     # sin contenedores
time make cluster secret deploy test
```

**Evidencias**

![Reconstrucción completa con time](img/p7-reconstruccion.png)

**Resultado:**

- `make cluster` crea el clúster con 1 server, 2 agents y el loadbalancer, y espera a que los 3 nodos estén `Ready`.
- `make secret` crea el namespace y el Secret `postgres-secret` desde `.env`.
- `make deploy` aplica `k8s/` con Kustomize y espera el rollout de web, envios, postgres y adminer.
- `make test` devuelve `OK (200)` para `web`, `envios` y `adminer.nortelog.localhost`.

**Tiempo total: 1 min 14 s** (`real 1m13.911s`), con las imágenes ya en la caché de Docker. En la pipeline de GitHub Actions, sobre un ejecutor limpio, el trabajo de despliegue tarda un tiempo similar.

**Conclusión:** el entorno completo es reproducible desde el repositorio con un solo comando y sin pasos manuales, lo que demuestra que todo está definido como código (`k3d/cluster.yaml`, manifiestos en `k8s/` y `Makefile`). El procedimiento detallado está en el runbook [RB-01](../runbooks/RB-01-despliegue-desde-cero.md).

---

## Resumen

| # | Prueba | Resultado |
|---|---|---|
| 1 | Autorreparación | ✅ Pod recreado en 11 s |
| 2 | Reparto de carga | ✅ 9 peticiones repartidas 3/3/3 |
| 3 | Escalado | ✅ 3 → 5 → 2 réplicas |
| 4 | Actualización y vuelta atrás | ✅ v1.10.3 → v1.11.0 → v1.10.3 |
| 5 | Caída de un nodo | ✅ web y envios sin caída; adminer (1 réplica) caído ~1,5 min |
| 6 | Persistencia | ✅ a) sí · b) sí · c) no, explicado |
| 7 | Reconstrucción total | ✅ 1 min 14 s |
