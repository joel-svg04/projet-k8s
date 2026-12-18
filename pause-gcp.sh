#!/usr/bin/env bash
# Met le projet en pause : 0 machine allumée (la config, la base et l'IP sont conservées).
set -euo pipefail
ZONE="${ZONE:-europe-west1-b}"; CLUSTER="${CLUSTER:-gke-projet-k8s}"
gcloud container clusters resize "$CLUSTER" --zone "$ZONE" --num-nodes 0 --quiet
echo "Pause OK : plus aucune VM ne tourne."
