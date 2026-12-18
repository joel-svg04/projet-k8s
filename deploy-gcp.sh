#!/usr/bin/env bash
# =============================================================================
#  Déploiement complet du projet K8s sur Google Cloud (GKE), en UN SEUL script :
#    1. active les API et crée le cluster Kubernetes managé (GKE)
#    2. déploie la base de données (PostgreSQL) et l'application
#    3. niveau 2 : 2 réplicas de l'app derrière un load balancer Google Cloud
#
#  Usage :   ./deploy-gcp.sh        -> niveau 2 (par défaut)
#            ./deploy-gcp.sh 1      -> niveau 1
#  Options : ZONE=europe-west1-b CLUSTER=gke-projet-k8s MACHINE=e2-standard-2 ./deploy-gcp.sh
#  Prérequis : gcloud connecté. Google Cloud Shell convient tel quel.
# =============================================================================
set -euo pipefail

LEVEL="${1:-2}"
ZONE="${ZONE:-europe-west1-b}"
CLUSTER="${CLUSTER:-gke-projet-k8s}"
MACHINE="${MACHINE:-e2-standard-2}"
NODE_COUNT="${NODE_COUNT:-1}"
NS="projet-k8s"
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

step() { printf '\n\033[1;34m==> %s\033[0m\n' "$*"; }
ok()   { printf '\033[1;32m✔ %s\033[0m\n' "$*"; }

if [[ "$LEVEL" != "1" && "$LEVEL" != "2" ]]; then
  echo "Niveau inconnu : $LEVEL (attendu : 1 ou 2)"; exit 1
fi
REPLICAS=$([[ "$LEVEL" == "2" ]] && echo 2 || echo 1)

step "Vérification des outils et du projet Google Cloud"
command -v gcloud >/dev/null || { echo "gcloud introuvable : utilisez Google Cloud Shell."; exit 1; }
command -v kubectl >/dev/null || { echo "kubectl introuvable : gcloud components install kubectl"; exit 1; }
PROJECT="${PROJECT:-$(gcloud config get-value project 2>/dev/null || true)}"
if [[ -z "$PROJECT" || "$PROJECT" == "(unset)" ]]; then
  PROJECT="$(gcloud projects list --format='value(projectId)' --limit=1)"
fi
[[ -n "$PROJECT" ]] || { echo "Aucun projet Google Cloud trouvé."; exit 1; }
gcloud config set project "$PROJECT" >/dev/null 2>&1
ok "Projet : $PROJECT"

step "Activation des API nécessaires (Kubernetes Engine, Compute)"
gcloud services enable container.googleapis.com compute.googleapis.com
ok "API activées"

step "Cluster Kubernetes managé GKE : $CLUSTER ($ZONE, 5 à 10 min la première fois)"
if gcloud container clusters describe "$CLUSTER" --zone "$ZONE" >/dev/null 2>&1; then
  ok "Le cluster existe déjà, on le réutilise"
else
  gcloud container clusters create "$CLUSTER" \
    --zone "$ZONE" \
    --num-nodes "$NODE_COUNT" \
    --machine-type "$MACHINE" \
    --disk-size 30 \
    --release-channel regular \
    --quiet
  ok "Cluster créé"
fi
gcloud container clusters get-credentials "$CLUSTER" --zone "$ZONE"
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
  step "Load balancer Google Cloud (IP publique)"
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
echo "Pause : ./pause-gcp.sh   |   Reprise : ./resume-gcp.sh   |   Tout supprimer : ./destroy-gcp.sh"
