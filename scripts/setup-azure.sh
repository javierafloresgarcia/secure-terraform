#!/usr/bin/env bash
# One-time Azure setup. Run it in Azure Cloud Shell (Bash) as a subscription owner.
# It creates no passwords: GitHub logs in with short-lived tokens.
set -euo pipefail

REPO="javierafloresgarcia20-png/secure-terraform"
LOCATION="westus2"
APP_NAME="gh-secure-terraform"
LAB_RG="rg-devsecops-lab"
STATE_RG="rg-tfstate"

SUBSCRIPTION_ID=$(az account show --query id -o tsv)
TENANT_ID=$(az account show --query tenantId -o tsv)
STATE_ACCOUNT="tfstate$(printf '%s' "$SUBSCRIPTION_ID" | sha256sum | cut -c1-12)"

echo "Subscription: $(az account show --query name -o tsv)"
read -r -p "Use this subscription? (y/N) " ok
[[ "$ok" == "y" ]] || exit 1

# Repos created after July 15, 2026 put owner and repo IDs in the token subject.
REPO_JSON=$(curl -fsSL "https://api.github.com/repos/$REPO")
OWNER_ID=$(jq -r .owner.id <<<"$REPO_JSON")
REPO_ID=$(jq -r .id <<<"$REPO_JSON")
SUBJECT="repo:${REPO%/*}@${OWNER_ID}/${REPO#*/}@${REPO_ID}"

az provider register --namespace Microsoft.Network --wait
az provider register --namespace Microsoft.Storage --wait

az group create -n "$LAB_RG" -l "$LOCATION" -o none
az group create -n "$STATE_RG" -l "$LOCATION" -o none
az storage account create -n "$STATE_ACCOUNT" -g "$STATE_RG" -l "$LOCATION" \
  --sku Standard_LRS --min-tls-version TLS1_2 \
  --allow-blob-public-access false --allow-shared-key-access false -o none
az storage container-rm create --storage-account "$STATE_ACCOUNT" -g "$STATE_RG" -n tfstate -o none

CLIENT_ID=$(az ad app list --display-name "$APP_NAME" --query "[0].appId" -o tsv)
if [[ -z "$CLIENT_ID" ]]; then
  CLIENT_ID=$(az ad app create --display-name "$APP_NAME" --query appId -o tsv)
fi
SP_ID=$(az ad sp list --filter "appId eq '$CLIENT_ID'" --query "[0].id" -o tsv)
if [[ -z "$SP_ID" ]]; then
  SP_ID=$(az ad sp create --id "$CLIENT_ID" --query id -o tsv)
fi

add_credential() {
  local name=$1 subject=$2
  if [[ -z "$(az ad app federated-credential list --id "$CLIENT_ID" --query "[?name=='$name'].id" -o tsv)" ]]; then
    az ad app federated-credential create --id "$CLIENT_ID" -o none --parameters "$(jq -n \
      --arg name "$name" --arg subject "$subject" \
      '{name: $name, subject: $subject, issuer: "https://token.actions.githubusercontent.com", audiences: ["api://AzureADTokenExchange"]}')"
  fi
}
add_credential main "$SUBJECT:ref:refs/heads/main"
add_credential azure-lab "$SUBJECT:environment:azure-lab"

LAB_SCOPE=$(az group show -n "$LAB_RG" --query id -o tsv)
STATE_SCOPE=$(az storage account show -n "$STATE_ACCOUNT" -g "$STATE_RG" --query id -o tsv)
az role assignment create --assignee-object-id "$SP_ID" --assignee-principal-type ServicePrincipal \
  --role Contributor --scope "$LAB_SCOPE" -o none
az role assignment create --assignee-object-id "$SP_ID" --assignee-principal-type ServicePrincipal \
  --role "Storage Blob Data Contributor" --scope "$STATE_SCOPE" -o none

cat <<DONE

Add these in GitHub under Settings > Secrets and variables > Actions > Secrets:
  ARM_CLIENT_ID        $CLIENT_ID
  ARM_TENANT_ID        $TENANT_ID
  ARM_SUBSCRIPTION_ID  $SUBSCRIPTION_ID
  TFSTATE_ACCOUNT      $STATE_ACCOUNT
DONE