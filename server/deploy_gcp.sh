#!/usr/bin/env bash
set -euo pipefail

# 一鍵將本機 fitrace-live 的 server/ 與 web/ 部署至 GCP 台灣機房 VM。
# 用法：
#   ./server/deploy_gcp.sh
#   FITRACE_DOMAIN=live.example.com ./server/deploy_gcp.sh

PROJECT="${GCP_PROJECT:-fitrace-live-tw}"
ZONE="${GCP_ZONE:-asia-east1-b}"
VM="${GCP_VM:-fitrace-live-vm}"
CUSTOM_DOMAIN="${FITRACE_DOMAIN:-}"

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
TMP_TAR="$(mktemp /tmp/fitrace-live-deploy.XXXXXX.tar.gz)"
trap 'rm -f "$TMP_TAR"' EXIT

echo ">>> Packaging server/ and web/ from ${REPO_ROOT}..."
tar -czf "$TMP_TAR" -C "$REPO_ROOT" \
  --exclude='server/target*' \
  --exclude='server/*.db*' \
  server web

echo ">>> Uploading package and setup script to ${VM} (${PROJECT}/${ZONE})..."
gcloud compute scp --quiet --project="$PROJECT" --zone="$ZONE" \
  "$TMP_TAR" "${VM}:/tmp/fitrace-live-deploy.tar.gz"
gcloud compute scp --quiet --project="$PROJECT" --zone="$ZONE" \
  "${SCRIPT_DIR}/setup_vm.sh" "${VM}:/tmp/setup_vm.sh"

echo ">>> Running setup and release build on ${VM}..."
if [ -n "$CUSTOM_DOMAIN" ]; then
  gcloud compute ssh --quiet --project="$PROJECT" --zone="$ZONE" "$VM" \
    --command="FITRACE_DOMAIN='${CUSTOM_DOMAIN}' bash /tmp/setup_vm.sh"
else
  gcloud compute ssh --quiet --project="$PROJECT" --zone="$ZONE" "$VM" \
    --command="bash /tmp/setup_vm.sh"
fi

EXT_IP="$(gcloud compute instances describe "$VM" --project="$PROJECT" --zone="$ZONE" --format='get(networkInterfaces[0].accessConfigs[0].natIP)')"
DOMAIN="${CUSTOM_DOMAIN:-${EXT_IP//./-}.sslip.io}"

echo ">>> Verifying https://${DOMAIN}/rooms ..."
curl -fsS "https://${DOMAIN}/rooms"
echo ""
echo ">>> Live!"
echo "    Display: https://${DOMAIN}/display"
echo "    Admin:   https://${DOMAIN}/admin"
echo "    Direct:  ${EXT_IP}:8080"
