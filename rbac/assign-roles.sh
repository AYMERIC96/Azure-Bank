#!/usr/bin/env bash
set -euo pipefail

CSV="$(dirname "$0")/role-assignments.csv"
LOCATION="francecentral"
SUB_ID=$(az account show --query id -o tsv)
echo "Abonnement : $SUB_ID"

while IFS=, read -r groupe role rg <&3 || [ -n "${groupe:-}" ]; do
  # 1. Groupe de ressources (cree s'il n'existe pas)
  if [ "$(az group exists --name "$rg")" = "false" ]; then
    az group create --name "$rg" --location "$LOCATION" \
      --tags projet=azure-bank environnement=formation -o none
    echo "Groupe de ressources cree : $rg"
  fi
  scope="/subscriptions/$SUB_ID/resourceGroups/$rg"

  # 2. Groupe Entra ID (le departement)
  gid=$(az ad group list --display-name "$groupe" --query '[0].id' -o tsv)
  if [ -z "$gid" ]; then
    echo "ERREUR : groupe $groupe introuvable dans Entra ID"
    exit 1
  fi

  # 3. Attribution du role (ignoree si elle existe deja)
  existing=$(az role assignment list --assignee "$gid" --role "$role" \
    --scope "$scope" --query '[0].id' -o tsv)
  if [ -n "$existing" ]; then
    echo "Deja attribue : $groupe -> $role sur $rg"
  else
    az role assignment create --assignee-object-id "$gid" \
      --assignee-principal-type Group --role "$role" --scope "$scope" -o none
    echo "OK : $groupe -> $role sur $rg"
  fi
done 3< <(tail -n +2 "$CSV" | tr -d '\r')