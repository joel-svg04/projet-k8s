#!/usr/bin/env bash
# =============================================================================
#  Déploiement complet du projet K8s sur Azure, en UN SEUL script :
#    1. crée le groupe de ressources et le cluster Kubernetes managé (AKS)
#    2. déploie la base de données (PostgreSQL) et l'application
#    3. niveau 2 : 2 réplicas de l'app derrière un load balancer Azure
#
#  Usage :   ./deploy.sh            -> niveau 2 (par défaut)
#            ./deploy.sh 1          -> niveau 1
#  Options (variables d'environnement) :
#            LOCATION=eastus RG=J_Z_lab CLUSTER=aks-projet-k8s NODE_SIZE=Standard_B2s ./deploy.sh
#  Prérequis : Azure CLI connecté (az login). Azure Cloud Shell convient tel quel.
# =============================================================================
set -euo pipefail

LEVEL="${1:-2}"
RG="${RG:-J_Z_lab}"
LOCATION="${LOCATION:-eastus}"
CLUSTER="${CLUSTER:-aks-projet-k8s}"
NODE_SIZE="${NODE_SIZE:-Standard_B2s}"
NODE_COUNT="${NODE_COUNT:-1}"
NS="projet-k8s"
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

step() { printf '\n\033[1;34m==> %s\033[0m\n' "$*"; }
ok()   { printf '\033[1;32m✔ %s\033[0m\n' "$*"; }

if [[ "$LEVEL" != "1" && "$LEVEL" != "2" ]]; then
  echo "Niveau inconnu : $LEVEL (attendu : 1 ou 2)"; exit 1
fi
REPLICAS=$([[ "$LEVEL" == "2" ]] && echo 2 || echo 1)

step "Vérification des outils et de la connexion Azure"
command -v az >/dev/null || { echo "Azure CLI introuvable : installez-la ou utilisez Azure Cloud Shell."; exit 1; }
az account show >/dev/null 2>&1 || { echo "Non connecté à Azure : lancez 'az login' d'abord."; exit 1; }
if ! command -v kubectl >/dev/null; then
  echo "kubectl absent, installation via az aks install-cli..."
  az aks install-cli --install-location "$HOME/.local/bin/kubectl" >/dev/null
  export PATH="$HOME/.local/bin:$PATH"
fi
ok "Abonnement : $(az account show --query name -o tsv)"

step "Vérification des fournisseurs Azure nécessaires"
for p in Microsoft.ContainerService Microsoft.Compute Microsoft.Network Microsoft.Storage; do
  if [[ "$(az provider show -n "$p" --query registrationState -o tsv 2>/dev/null)" != "Registered" ]]; then
    az provider register --namespace "$p" --wait >/dev/null || echo "  Impossible d'enregistrer $p (droits insuffisants ?)"
  fi
done
ok "Fournisseurs prêts"

step "Groupe de ressources $RG ($LOCATION)"
if az group show -n "$RG" -o none 2>/dev/null; then
  LOCATION="$(az group show -n "$RG" --query location -o tsv)"
  ok "Groupe de ressources existant réutilisé (région $LOCATION)"
else
  az group create --name "$RG" --location "$LOCATION" -o none
  ok "Groupe de ressources créé"
fi

step "Cluster Kubernetes managé AKS : $CLUSTER (5 à 10 min la première fois)"
if az aks show -g "$RG" -n "$CLUSTER" -o none 2>/dev/null; then
  ok "Le cluster existe déjà, on le réutilise"
else
  az aks create \
    --resource-group "$RG" \
    --name "$CLUSTER" \
    --location "$LOCATION" \
    --tier free \
    --node-count "$NODE_COUNT" \
    --node-vm-size "$NODE_SIZE" \
    --generate-ssh-keys \
    -o none
  ok "Cluster créé"
fi
az aks get-credentials -g "$RG" -n "$CLUSTER" --overwrite-existing -o none
kubectl get nodes -o wide

step "Namespace, secret de la base et code de l'application"
kubectl apply -f "$DIR/k8s/00-namespace.yaml"
if ! kubectl -n "$NS" get secret db-secret >/dev/null 2>&1; then
  DB_PASSWORD="$(openssl rand -base64 24 | tr -dc 'A-Za-z0-9' | head -c 24)"
  kubectl -n "$NS" create secret generic db-secret \
    --from-literal=DB_NAME=appdb \
    --from-literal=DB_USER=appuser \
    --from-literal=DB_PASSWORD="$DB_PASSWORD"
  ok "Secret généré (mot de passe aléatoire, jamais écrit en clair dans les fichiers)"
else
  ok "Secret déjà présent, conservé"
fi
kubectl -n "$NS" create configmap app-code --from-file=server.js="$DIR/app/server.js" \
  --dry-run=client -o yaml | kubectl apply -f -

step "Conteneur base de données (PostgreSQL)"
kubectl apply -f "$DIR/k8s/10-postgres.yaml"
kubectl -n "$NS" rollout status deployment/postgres --timeout=300s

step "Conteneur(s) application : $REPLICAS réplica(s)"
kubectl apply -f "$DIR/k8s/20-app.yaml"
kubectl -n "$NS" scale deployment/app --replicas="$REPLICAS"
kubectl -n "$NS" rollout restart deployment/app >/dev/null   # prend en compte un code modifié
kubectl -n "$NS" rollout status deployment/app --timeout=300s

if [[ "$LEVEL" == "2" ]]; then
  step "Load balancer Azure (IP publique)"
  kubectl apply -f "$DIR/k8s/30-service-lb.yaml"
  IP=""
  for _ in $(seq 1 60); do
    IP="$(kubectl -n "$NS" get svc app -o jsonpath='{.status.loadBalancer.ingress[0].ip}' 2>/dev/null || true)"
    [[ -n "$IP" ]] && break
    echo "  en attente de l'IP publique..."; sleep 5
  done
  [[ -n "$IP" ]] || { echo "Pas d'IP publique après 5 min, vérifiez : kubectl -n $NS get svc app"; exit 1; }
  ok "IP publique : $IP"

  step "Test de répartition de charge (10 requêtes)"
  for _ in $(seq 1 30); do curl -fs -o /dev/null "http://$IP/" && break; sleep 3; done
  for i in $(seq 1 10); do
    printf '  requête %2d -> %s\n' "$i" "$(curl -s -D - -o /dev/null "http://$IP/" | awk -F': ' 'tolower($1)=="x-pod"{print $2}' | tr -d '\r')"
  done
else
  kubectl apply -f "$DIR/k8s/30-service-interne.yaml"
fi

step "État final du déploiement"
kubectl -n "$NS" get deployments,pods,svc,pvc -o wide

echo
if [[ "$LEVEL" == "2" ]]; then
  ok "Application accessible sur : http://$IP"
else
  ok "Niveau 1 déployé. Pour accéder à l'app : kubectl -n $NS port-forward svc/app 8080:80  puis http://localhost:8080"
fi
echo "Pour tout supprimer (et ne plus rien payer) : ./destroy.sh  |  Pour mettre en pause : az aks stop -g $RG -n $CLUSTER"
