#!/usr/bin/env bash
# Supprime le cluster AKS (et avec lui ses VM, disques et IP publique).
# Le groupe de ressources lui-même est CONSERVÉ (il est fourni par le professeur).
set -euo pipefail
RG="${RG:-J_Z_lab}"
CLUSTER="${CLUSTER:-aks-projet-k8s}"
echo "Suppression du cluster $CLUSTER dans le groupe $RG..."
az aks delete -g "$RG" -n "$CLUSTER" --yes --no-wait
echo "Suppression lancée (5 à 10 min). Suivi : az aks list -g $RG -o table"
