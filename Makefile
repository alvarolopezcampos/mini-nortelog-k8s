CLUSTER ?= nortelog
NAMESPACE ?= nortelog
IMAGE ?= nortelog/tracking:dev

.PHONY: cluster-up cluster-down namespace secret image import deploy up test status logs resilience

cluster-up:
	k3d cluster create --config k3d.yaml

cluster-down:
	k3d cluster delete $(CLUSTER)

namespace:
	kubectl apply -f k8s/00-namespace.yaml

secret: namespace
	: "$${DB_USER:?Set DB_USER in the environment}" "$${DB_NAME:?Set DB_NAME in the environment}" "$${DB_PASSWORD:?Set DB_PASSWORD in the environment}"
	kubectl create secret generic db-credentials -n $(NAMESPACE) \
		--from-literal=username="$${DB_USER}" \
		--from-literal=database="$${DB_NAME}" \
		--from-literal=pass"word"="$${DB_PASSWORD}" \
		--dry-run=client -o yaml | kubectl apply -f -

image:
	docker build -t $(IMAGE) .

import: image
	k3d image import $(IMAGE) --cluster $(CLUSTER)

deploy: secret
	kubectl apply -f k8s/

up: import deploy

test:
	python3 -m unittest discover -s app/tests -v

status:
	kubectl get pods,services,ingress -n $(NAMESPACE)

logs:
	kubectl logs -n $(NAMESPACE) deployment/tracking --all-containers=true --tail=100

resilience:
	@echo "Ejecuta: kubectl delete pod -n $(NAMESPACE) -l app=tracking"
	@echo "Comprueba la recuperación con: kubectl rollout status deployment/tracking -n $(NAMESPACE)"
