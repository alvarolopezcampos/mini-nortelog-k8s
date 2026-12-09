# ADR-001: k3d para el clúster local

- Estado: Aceptado
- Fecha: 2026-12-09

## Contexto

El proyecto necesita un clúster Kubernetes local repetible para practicar
despliegues, almacenamiento persistente, servicios e Ingress sin depender de
una suscripción cloud.

## Decisión

Usar k3d para ejecutar k3s dentro de contenedores Docker. La configuración
`k3d.yaml` define un nodo servidor y uno agente y publica HTTP/HTTPS del
balanceador local en los puertos 8080/8443. Se mantiene Traefik, el Ingress
Controller que k3s instala por defecto.

## Consecuencias

- El clúster se crea y elimina rápidamente con los objetivos de Makefile.
- Docker y k3d son requisitos locales.
- Los datos del volumen persistente viven en el clúster y se pierden al
  eliminarlo; exporta las copias de seguridad antes de hacerlo.
- Los puertos configurados son locales y el entorno no pretende ser una
  configuración de producción.
