#!/usr/bin/env bash
set -euo pipefail

DOMAIN=$(az rest --method get --url "https://graph.microsoft.com/v1.0/domains" \
  --query "value[?isDefault].id | [0]" -o tsv)
CSV="$(dirname "$0")/employees.csv"
echo "Domaine du tenant : $DOMAIN"

# 1. Groupes (departements), deduits du CSV
for dept in $(tail -n +2 "$CSV" | tr -d '\r' | cut -d, -f3 | sort -u); do
  if [ -z "$(az ad group list --display-name "$dept" --query '[0].id' -o tsv)" ]; then
    az ad group create --display-name "$dept" --mail-nickname "$dept" \
      --description "Departement $dept" -o none
    echo "Groupe cree : $dept"
  else
    echo "Groupe existant : $dept"
  fi
done

# 2. Employes
while IFS=, read -r prenom nom dept fonction; do
  upn="${prenom,,}.${nom,,}@$DOMAIN"
  if az ad user show --id "$upn" -o none 2>/dev/null; then
    echo "Utilisateur existant, ignore : $upn"
    continue
  fi
  pass="Az$(openssl rand -base64 12 | tr -d '/+=')9!"
  az ad user create --display-name "$prenom $nom" \
    --user-principal-name "$upn" --password "$pass" \
    --force-change-password-next-sign-in true -o none
  uid=$(az ad user show --id "$upn" --query id -o tsv)
  # Poste et departement : non gérés par "az ad user create", on passe par Microsoft Graph
  az rest --method PATCH --url "https://graph.microsoft.com/v1.0/users/$uid" \
    --body "{\"jobTitle\":\"$fonction\",\"department\":\"$dept\"}" -o none
  gid=$(az ad group list --display-name "$dept" --query '[0].id' -o tsv)
  az ad group member add --group "$gid" --member-id "$uid"
  echo "OK : $upn -> $dept"
done < <(tail -n +2 "$CSV" | tr -d '\r')