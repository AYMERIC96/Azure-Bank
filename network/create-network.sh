#!/usr/bin/env bash
# Azure Bank - Etape 3 : Reseau (VNet, sous-reseaux, NSG)
# Idempotent : peut etre relance sans erreur ni doublon.
# Usage (Cloud Shell, Bash) : ./create-network.sh

set -euo pipefail

# --- Parametres -------------------------------------------------------------
RG="rg-azurebank-infra"
LOCATION="francecentral"
VNET="vnet-azurebank"
VNET_PREFIX="10.0.0.0/16"
TAGS=(projet=azure-bank environnement=formation)

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SUBNETS_CSV="$DIR/subnets.csv"
RULES_CSV="$DIR/nsg-rules.csv"

# Lit un CSV sans l'en-tete et sans les retours chariot Windows (\r)
csv() { tail -n +2 "$1" | tr -d '\r' | grep -v '^[[:space:]]*$'; }

# --- 0. Verifications -------------------------------------------------------
az group show -n "$RG" -o none 2>/dev/null \
  || { echo "ERREUR : groupe de ressources $RG introuvable"; exit 1; }
echo "Groupe de ressources $RG : OK"

# --- 1. VNet ----------------------------------------------------------------
# On ne recree pas un VNet existant : un nouveau 'create' pourrait retirer ses sous-reseaux.
if az network vnet show -g "$RG" -n "$VNET" -o none 2>/dev/null; then
  echo "VNet $VNET : existe deja"
else
  az network vnet create -g "$RG" -n "$VNET" -l "$LOCATION" \
    --address-prefixes "$VNET_PREFIX" --tags "${TAGS[@]}" -o none
  echo "VNet $VNET : cree ($VNET_PREFIX)"
fi

# --- 2. NSG (un par sous-reseau, liste tiree de subnets.csv) ----------------
for nsg in $(csv "$SUBNETS_CSV" | cut -d, -f3 | sort -u); do
  # Meme logique : un 'create' sur un NSG existant effacerait ses regles.
  if az network nsg show -g "$RG" -n "$nsg" -o none 2>/dev/null; then
    echo "NSG $nsg : existe deja"
  else
    az network nsg create -g "$RG" -n "$nsg" -l "$LOCATION" --tags "${TAGS[@]}" -o none
    echo "NSG $nsg : cree"
  fi
done

# --- 3. Regles NSG ----------------------------------------------------------
# 'rule create' remplace une regle de meme nom : relancer met a jour, sans doublon.
# Lecture sur le descripteur 3 pour que 'az' n'avale pas le CSV.
while IFS=, read -r nsg name priority direction source port protocol access <&3; do
  az network nsg rule create -g "$RG" --nsg-name "$nsg" -n "$name" \
    --priority "$priority" --direction "$direction" \
    --source-address-prefixes "$source" --source-port-ranges '*' \
    --destination-address-prefixes '*' --destination-port-ranges "$port" \
    --protocol "$protocol" --access "$access" -o none
  echo "Regle $nsg/$name ($priority, $access, port $port) : OK"
done 3< <(csv "$RULES_CSV")

# --- 4. Sous-reseaux + association NSG --------------------------------------
while IFS=, read -r name prefix nsg <&3; do
  if az network vnet subnet show -g "$RG" --vnet-name "$VNET" -n "$name" -o none 2>/dev/null; then
    az network vnet subnet update -g "$RG" --vnet-name "$VNET" -n "$name" \
      --network-security-group "$nsg" -o none
    echo "Sous-reseau $name : existe deja, NSG $nsg associe"
  else
    az network vnet subnet create -g "$RG" --vnet-name "$VNET" -n "$name" \
      --address-prefixes "$prefix" --network-security-group "$nsg" -o none
    echo "Sous-reseau $name : cree ($prefix) avec $nsg"
  fi
done 3< <(csv "$SUBNETS_CSV")

# --- 5. Verification --------------------------------------------------------
echo
echo "=== Sous-reseaux de $VNET ==="
az network vnet subnet list -g "$RG" --vnet-name "$VNET" \
  --query "[].{Nom:name, Plage:addressPrefixes[0] || addressPrefix, NSG:networkSecurityGroup.id}" -o tsv \
  | awk -F'\t' '{ n = split($3, p, "/"); printf "%-10s %-14s %s\n", $1, $2, p[n] }'

for nsg in $(csv "$SUBNETS_CSV" | cut -d, -f3 | sort -u); do
  echo
  echo "=== $nsg ==="
  az network nsg rule list -g "$RG" --nsg-name "$nsg" \
    --query "sort_by([], &priority)[].{Prio:priority, Nom:name, Source:sourceAddressPrefix, Port:destinationPortRange, Action:access}" \
    -o table
done

echo
echo "Etape 3 terminee."
