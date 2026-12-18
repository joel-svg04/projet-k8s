#!/usr/bin/env bash
# Supprime le cluster GKE (VM, disques, load balancer compris).
set -euo pipefail
ZONE="${ZONE:-europe-west1-b}"; CLUSTER="${CLUSTER:-gke-projet-k8s}"
gcloud container clusters delete "$CLUSTER" --zone "$ZONE" --quiet
echo "Cluster supprimé. Vérifiez aussi les disques restants : gcloud compute disks list"
