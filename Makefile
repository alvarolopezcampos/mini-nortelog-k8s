# mini-nortelog-k8s: ciclo de vida completo del clúster
# Uso: cp .env.example .env && make cluster secret deploy test

.RECIPEPREFIX = >
SHELL := /bin/bash

CLUSTER := mini-nortelog
NS      := mini-nortelog
CONFIG  := k3d/cluster.yaml
URL     := http://localhost:8080
HOSTS   := web.nortelog.localhost envios.nortelog.localhost adminer.nortelog.localhost
DEPLOYS := web envios postgres adminer
IMAGES  := nginx:1.27.3-alpine traefik/whoami:v1.10.3 postgres:16.6-alpine adminer:4.8.1

.PHONY: help cluster secret deploy test images stop start destroy status

help: ## Muestra los objetivos disponibles
> @grep -E '^[a-z]+:.*## ' $(MAKEFILE_LIST) | awk -F':.*## ' '{printf "  %-8s %s\n", $$1, $$2}'

cluster: ## Crea el clúster desde k3d/cluster.yaml
> @if k3d cluster get $(CLUSTER) >/dev/null 2>&1; then \
>   echo "El clúster $(CLUSTER) ya existe"; \
> else \
>   k3d cluster create --config $(CONFIG); \
> fi
> kubectl wait --for=condition=Ready nodes --all --timeout=120s

secret: ## Crea el Secret de PostgreSQL a partir de .env
> @test -f .env || { echo "Falta .env: ejecuta cp .env.example .env"; exit 1; }
> kubectl apply -f k8s/namespace.yaml
> kubectl create secret generic postgres-secret -n $(NS) --from-env-file=.env \
>   --dry-run=client -o yaml | kubectl apply -f -
> kubectl label secret postgres-secret -n $(NS) app=postgres part-of=mini-nortelog --overwrite

deploy: ## Despliega todo con kustomize y espera a que esté listo
> kubectl apply -k k8s/
> @for d in $(DEPLOYS); do \
>   kubectl rollout status deployment/$$d -n $(NS) --timeout=180s || exit 1; \
> done

test: ## Comprueba que las 3 URLs responden con HTTP 200
> @fallo=0; \
> for h in $(HOSTS); do \
>   for i in $$(seq 1 30); do \
>     code=$$(curl -s -o /dev/null -w '%{http_code}' --max-time 5 -H "Host: $$h" $(URL) || true); \
>     [ "$$code" = "200" ] && break; \
>     sleep 2; \
>   done; \
>   if [ "$$code" = "200" ]; then echo "OK     $$h ($$code)"; \
>   else echo "FALLO  $$h ($$code)"; fallo=1; fi; \
> done; \
> exit $$fallo

images: ## Descarga las imágenes y las importa al clúster
> @for i in $(IMAGES); do docker pull $$i || exit 1; done
> k3d image import $(IMAGES) -c $(CLUSTER)

stop: ## Para el clúster sin borrarlo (libera memoria en WSL)
> k3d cluster stop $(CLUSTER)

start: ## Arranca el clúster parado
> k3d cluster start $(CLUSTER)
> kubectl wait --for=condition=Ready nodes --all --timeout=120s

destroy: ## Borra el clúster
> k3d cluster delete $(CLUSTER)

status: ## Muestra nodos y recursos del namespace
> kubectl get nodes -o wide
> kubectl get all,ingress,pvc,configmap,secret -n $(NS)
