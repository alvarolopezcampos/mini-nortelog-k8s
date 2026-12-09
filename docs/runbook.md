# Runbook local de Nortelog

## Estado y diagnóstico

1. Comprueba los recursos con `make status` y `kubectl get events -n nortelog
   --sort-by=.lastTimestamp`.
2. Si un pod no está `Ready`, consulta `kubectl describe pod -n nortelog
   <pod>` y `kubectl logs -n nortelog <pod>`.
3. Verifica los endpoints de salud: `/healthz` (liveness) y `/readyz`
   (readiness) del servicio tracking.
4. Comprueba que Traefik está disponible con
   `kubectl get pods -n kube-system` y que el Ingress tiene sus dos hosts con
   `kubectl describe ingress nortelog -n nortelog`.
5. Si PostgreSQL no arranca, comprueba que existe `db-credentials` y que el
   PVC `postgres-data-postgres-0` está `Bound`.

## Prueba de resiliencia

El microservicio tiene dos réplicas y Kubernetes las recrea si se elimina un
pod. Ejecuta:

```sh
kubectl delete pod -n nortelog -l app=tracking
kubectl rollout status deployment/tracking -n nortelog
kubectl get pods -n nortelog -l app=tracking
curl -H 'Host: nortelog.local' http://127.0.0.1:8080/api/shipments/NL-1001
```

Para validar persistencia, inicia sesión en Adminer, crea una tabla temporal
en la base configurada, elimina el pod `postgres-0` y espera a que vuelva a
estar `Ready`. El PVC del StatefulSet se conserva y la tabla debe seguir
disponible. No elimines el PVC durante esta prueba.

## Copia y restauración de PostgreSQL

Desde el clúster, genera un volcado lógico y cópialo al host:

```sh
kubectl exec -n nortelog postgres-0 -- sh -c \
  'pg_dump -U "$POSTGRES_USER" "$POSTGRES_DB"' > nortelog.sql
```

Para restaurar en una base inicializada con las mismas credenciales:

```sh
kubectl exec -i -n nortelog postgres-0 -- sh -c \
  'psql -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" "$POSTGRES_DB"' < nortelog.sql
```

Guarda `nortelog.sql` fuera del clúster y protege el archivo como dato
confidencial. Eliminar el clúster con `make cluster-down` elimina su volumen
local; haz y verifica una copia antes de ejecutar ese comando.

## Credenciales

`make up` requiere `DB_USER`, `DB_NAME` y `DB_PASSWORD` en el entorno. El
Secret se crea/actualiza con `kubectl create secret ... --dry-run=client` y no
se versionan credenciales. Para cambiar credenciales en una base ya creada,
planifica también la actualización del usuario dentro de PostgreSQL; cambiar
el Secret por sí solo no modifica usuarios existentes.
