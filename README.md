# Projet Kubernetes : application + base de données + load balancer

Déploiement entièrement automatisé avec **un seul script**, y compris la création du Kubernetes managé.
Le projet est déployé sur **Google Cloud (GKE)** avec `deploy-gcp.sh`. Une version **Azure (AKS)** équivalente est fournie avec `deploy.sh`.

| | Niveau 1 (`./deploy-gcp.sh 1`) | Niveau 2 (`./deploy-gcp.sh`, par défaut) |
|---|---|---|
| Kubernetes managé | Cluster GKE créé par le script | Cluster GKE créé par le script |
| Conteneur(s) application | 1 | 2 |
| Conteneur base de données | 1 (PostgreSQL 16) | 1 (PostgreSQL 16) |
| Load balancer | non (service interne) | oui, IP publique |

## Architecture (niveau 2)

```
Internet ──> Load balancer (Service type LoadBalancer, IP publique)
                 ├──> pod app #1 (Node.js) ─┐
                 └──> pod app #2 (Node.js) ─┴──> Service postgres (interne) ──> pod PostgreSQL ──> disque persistant (PVC)
```

## Contenu

| Fichier | Rôle |
|---|---|
| `deploy-gcp.sh` | Crée le cluster GKE et déploie tout (script unique) |
| `pause-gcp.sh` / `resume-gcp.sh` | Éteint / rallume les machines sans rien perdre |
| `destroy-gcp.sh` | Supprime le cluster |
| `demo.sh` | Démonstration guidée en 10 étapes |
| `deploy.sh` / `destroy.sh` | Même déploiement sur Azure (AKS) |
| `app/server.js` | Mini application web : affiche le pod qui répond et compte les visites en base |
| `k8s/` | Manifestes Kubernetes : namespace, PostgreSQL + volume, application, services |

## Lancer

Depuis Google Cloud Shell :

```bash
chmod +x *.sh
./deploy-gcp.sh      # niveau 2
./deploy-gcp.sh 1    # niveau 1
./demo.sh            # démonstration
```

## Choix techniques

- Mot de passe de la base généré aléatoirement au déploiement et stocké dans un **Secret** : aucun secret dans le code.
- Base de données **non exposée** sur Internet (Service ClusterIP) : seule l'application est publique.
- Données conservées grâce à un **PersistentVolumeClaim** (disque managé).
- **Readiness probes** : aucun trafic n'est envoyé à un pod qui n'est pas prêt.
- Script **idempotent** : il peut être relancé sans tout recréer.
