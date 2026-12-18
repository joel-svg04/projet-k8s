#!/usr/bin/env bash
# Rallume le cluster après une pause et affiche l'URL de l'application.
set -euo pipefail
ZONE="${ZONE:-europe-west1-b}"; CLUSTER="${CLUSTER:-gke-projet-k8s}"; NS="projet-k8s"
gcloud container clusters resize "$CLUSTER" --zone "$ZONE" --num-nodes 1 --quiet
gcloud container clusters get-credentials "$CLUSTER" --zone "$ZONE"
kubectl -n "$NS" rollout status deployment/postgres --timeout=600s
kubectl -n "$NS" rollout status deployment/app --timeout=600s
kubectl -n "$NS" get pods,svc
echo "Application : http://$(kubectl -n "$NS" get svc app -o jsonpath='{.status.loadBalancer.ingress[0].ip}')"
