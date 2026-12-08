# Azure Bank

Infrastructure bancaire fictive sur Azure, construite pas à pas et automatisée avec Azure CLI.

## Objectif
Monter une infrastructure complète : départements, employés, droits, réseau, serveurs, supervision.

## Étapes
- [x] 1. Identités (Microsoft Entra ID)
- [x] 2. Droits (RBAC)
- [x] 3. Réseau
- [ ] 4. Calcul et stockage
- [ ] 5. Supervision et gouvernance

## Étape 1 : Identités (Microsoft Entra ID)

Création des départements (groupes de sécurité) et des employés (utilisateurs) de la banque.

| Département | Employés |
|---|---|
| DirectionGenerale | 2 |
| Accueil | 2 |
| RH | 10 |
| Marketing | 10 |
| Comptabilite | 10 |
| Technique | 10 |

Total : 44 employés dans 6 groupes. Un employé (Bresdel Deukam, RH) a été créé à la main dans le portail pour comprendre l'interface ; les 43 autres sont créés par le script.

### Fichiers
- `identity/employees.csv` : la liste des employés (`prenom,nom,departement,fonction`).
- `identity/create-identities.sh` : crée les groupes, les utilisateurs et les ajoute à leur groupe.

### Ce que fait le script
- Déduit les groupes à partir des départements du CSV.
- Crée chaque utilisateur avec un identifiant `prenom.nom@<domaine>.onmicrosoft.com`.
- Génère un mot de passe aléatoire par utilisateur (jamais affiché ni stocké) et impose son changement à la première connexion.
- Renseigne le poste et le département via Microsoft Graph.
- Est idempotent : un groupe ou un utilisateur déjà existant est ignoré.

### Lancer le script

Dans Azure Cloud Shell (Bash) :

```bash
git clone https://github.com/AYMERIC96/Azure-Bank.git
cd Azure-Bank/identity
bash create-identities.sh
```

### Problèmes fréquents
- `Timeout waiting for token ... graph.microsoft.com` : `az logout`, puis `az login --use-device-code --scope "https://graph.microsoft.com/.default"`.
- `Could not resolve host: github.com` : redémarrer Cloud Shell et recloner.
- Avertissement `Microsoft.CloudShell` non enregistré : `az provider register --namespace Microsoft.CloudShell`.

## Étape 2 : Droits (RBAC)

Le RBAC (Role-Based Access Control) décide **qui** peut faire **quoi** et **où**. Une attribution = un groupe + un rôle + une portée.

| Groupe (département) | Rôle | Portée |
|---|---|---|
| Technique | Contributor | `rg-azurebank-infra` |
| DirectionGenerale | Reader | `rg-azurebank-infra` |

- **Contributor** : peut créer et modifier les ressources, sans gérer les droits.
- **Reader** : peut seulement consulter.

Les droits sont donnés aux **groupes**, jamais aux personnes : un nouvel employé hérite des droits de son département.

### Lancer le script

Dans Azure Cloud Shell (Bash) :

```bash
git clone https://github.com/AYMERIC96/Azure-Bank.git
cd Azure-Bank/rbac
bash assign-roles.sh
```

Le script est idempotent : il crée le groupe de ressources s'il n'existe pas et ignore les attributions déjà faites.

### Ajouter une attribution

Ajouter une ligne dans `rbac/role-assignments.csv` (`groupe,role,groupe_ressources`), puis relancer le script.

## Étape 3 : Réseau

Un réseau virtuel (VNet) privé, découpé en trois sous-réseaux, un par couche de la banque. Chaque sous-réseau est protégé par un groupe de sécurité réseau (NSG) qui n'accepte que la couche précédente : c'est la **segmentation réseau** (défense en profondeur).

```
Internet ──80/443──► snet-web ──8080──► snet-app ──1433──► snet-data
          nsg-web             nsg-app             nsg-data
```

| Sous-réseau | Plage | Rôle | NSG | Accès autorisé en entrée |
|---|---|---|---|---|
| `snet-web` | `10.0.1.0/24` | Site web client (accueil) | `nsg-web` | Internet, ports 80 et 443 |
| `snet-app` | `10.0.2.0/24` | Application interne (bureaux) | `nsg-app` | `snet-web` seulement, port 8080 |
| `snet-data` | `10.0.3.0/24` | Base de données (coffre-fort) | `nsg-data` | `snet-app` seulement, port 1433 |

VNet : `vnet-azurebank`, espace d'adressage `10.0.0.0/16`, région France Central, groupe `rg-azurebank-infra`.

Par défaut, un NSG autorise tout le trafic interne au VNet (règle `AllowVnetInBound`, priorité 65000). `nsg-app` et `nsg-data` ajoutent donc une règle `Deny-Vnet-Inbound` (priorité 4000) pour bloquer le reste du VNet : par exemple, `snet-web` ne peut pas joindre directement `snet-data`.

Coût : VNet, sous-réseaux et NSG sont gratuits.

### Fichiers
- `network/subnets.csv` : les sous-réseaux (`name,prefix,nsg`).
- `network/nsg-rules.csv` : les règles des NSG (`nsg,name,priority,direction,source,port,protocol,access`).
- `network/create-network.sh` : crée le VNet, les NSG, les règles et les sous-réseaux, puis affiche une vérification.

### Ce que fait le script
- Crée le VNet et les NSG seulement s'ils n'existent pas (les recréer effacerait leurs sous-réseaux ou leurs règles).
- Crée ou met à jour chaque règle (une règle de même nom est remplacée, sans doublon).
- Crée chaque sous-réseau et lui associe son NSG ; s'il existe déjà, refait seulement l'association.
- S'arrête à la première erreur (`set -euo pipefail`).
- Est idempotent : il peut être relancé sans erreur.

### Lancer le script

Dans Azure Cloud Shell (Bash) :

```bash
git clone https://github.com/AYMERIC96/Azure-Bank.git
cd Azure-Bank/network
bash create-network.sh
```

### Ajouter une règle ou un sous-réseau

Ajouter une ligne dans `network/nsg-rules.csv` ou `network/subnets.csv`, puis relancer le script.

### Problèmes fréquents
- Un NSG associé à un sous-réseau ne peut pas être supprimé : supprimer d'abord le VNet (ou dissocier le NSG).
- La colonne `Plage` est vide dans `az network vnet subnet list` : les sous-réseaux récents utilisent `addressPrefixes` (liste) au lieu de `addressPrefix`.

## Nettoyage
Un script dans `cleanup/` supprime toutes les ressources pour préserver les crédits.