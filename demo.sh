#!/usr/bin/env bash
# =============================================================================
#  Démonstration du projet Kubernetes (GKE) — à lancer pendant la présentation.
#  Chaque étape affiche la commande, l'exécute, puis attend "Entrée".
#  Usage : ./demo.sh
# =============================================================================
set -uo pipefail

NS="projet-k8s"
ZONE="${ZONE:-europe-west1-b}"
CLUSTER="${CLUSTER:-gke-projet-k8s}"
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

titre() { printf '\n\033[1;34m==================== %s ====================\033[0m\n' "$*"; }
cmd()   { printf '\033[1;33m$ %s\033[0m\n' "$*"; eval "$*"; }
pause() { printf '\n\033[2m[Entrée pour continuer]\033[0m'; read -r _; }

# Connexion au cluster (silencieuse) si la session Cloud Shell l'a perdue
kubectl get ns "$NS" >/dev/null 2>&1 || \
  gcloud container clusters get-credentials "$CLUSTER" --zone "$ZONE" >/dev/null 2>&1

clear
titre "1. Le script de déploiement : ses 5 étapes"
cmd "grep -n 'step \"' '$DIR/deploy-gcp.sh'"
pause

titre "2. Le cluster Kubernetes managé (GKE) et son nœud"
cmd "gcloud container clusters list"
cmd "kubectl get nodes"
pause

titre "3. Ce qui tourne : 2 pods app + 1 pod PostgreSQL"
cmd "kubectl -n $NS get deployments,pods -o wide"
pause

titre "4. Les services : load balancer public + base interne"
cmd "kubectl -n $NS get svc"
IP="$(kubectl -n "$NS" get svc app -o jsonpath='{.status.loadBalancer.ingress[0].ip}')"
printf '\n\033[1;32mApplication accessible sur : http://%s\033[0m\n' "$IP"
pause

titre "5. La consigne donnée à Kubernetes : 2 réplicas"
cmd "grep -n 'replicas' '$DIR/k8s/20-app.yaml'"
cmd "grep -n 'type: LoadBalancer' '$DIR/k8s/30-service-lb.yaml'"
pause

titre "6. Répartition de charge : 10 requêtes, quel pod répond ?"
for i in $(seq 1 10); do
  pod="$(curl -s -D - -o /dev/null "http://$IP/" | awk -F': ' 'tolower($1)=="x-pod"{print $2}' | tr -d '\r')"
  printf '  requête %2d -> %s\n' "$i" "$pod"
done
pause

titre "7. Sécurité : le mot de passe est dans un Secret, pas dans le code"
cmd "kubectl -n $NS get secret db-secret"
cmd "grep -rn 'DB_PASSWORD' '$DIR/k8s/' | head -3"
pause

titre "8. Auto-réparation : on supprime un pod app"
VICTIME="$(kubectl -n "$NS" get pods -l app=web -o jsonpath='{.items[0].metadata.name}')"
cmd "kubectl -n $NS delete pod $VICTIME --wait=false"
sleep 2
cmd "kubectl -n $NS get pods"
echo
echo "Pendant ce temps, le site répond toujours :"
for i in 1 2 3; do
  printf '  requête %d -> HTTP %s\n' "$i" "$(curl -s -o /dev/null -w '%{http_code}' "http://$IP/")"
  sleep 1
done
pause

titre "9. Quelques secondes plus tard : de nouveau 2 pods app"
kubectl -n "$NS" rollout status deployment/app --timeout=120s
cmd "kubectl -n $NS get pods"
pause

titre "10. Les données sont conservées (disque persistant)"
cmd "kubectl -n $NS get pvc"
echo
cmd "curl -s http://$IP/ | grep -o 'visites enregistrées en base : <strong>[0-9]*' | sed 's/<strong>//'"
printf '\n\033[1;32mFin de la démo. Application : http://%s\033[0m\n' "$IP"
