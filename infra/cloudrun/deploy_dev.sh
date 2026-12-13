#!/usr/bin/env bash
# Build + deploy the private ffmpeg render service to the DEV project and point
# the dev Functions at it. Safe to re-run. Needs: gcloud (logged in with rights
# to the dev project) — `gcloud auth login`.
#
# After it finishes, redeploy the Functions so they pick up ASSEMBLY_SERVICE_URL:
#   firebase deploy --only functions --project tonecraft-vklabs-dev
set -euo pipefail

PROJECT="${PROJECT:-tonecraft-vklabs-dev}"
REGION="${REGION:-us-central1}"
SERVICE="${SERVICE:-tonecraft-render}"
REPO="${REPO:-tonecraft}"
IMAGE="${REGION}-docker.pkg.dev/${PROJECT}/${REPO}/render:latest"

# Never let this script touch anything but the dev project by accident.
if [[ "$PROJECT" != *-dev ]]; then
  echo "Refusing to deploy: PROJECT='$PROJECT' is not a *-dev project." >&2
  exit 1
fi

cd "$(git rev-parse --show-toplevel)"

echo "==> Enabling APIs on $PROJECT"
gcloud services enable run.googleapis.com cloudbuild.googleapis.com \
  artifactregistry.googleapis.com --project "$PROJECT"

echo "==> Ensuring Artifact Registry repo '$REPO'"
gcloud artifacts repositories describe "$REPO" --location "$REGION" --project "$PROJECT" >/dev/null 2>&1 \
  || gcloud artifacts repositories create "$REPO" --repository-format docker \
       --location "$REGION" --project "$PROJECT"

echo "==> Building image with Cloud Build"
gcloud builds submit --project "$PROJECT" \
  --config infra/cloudrun/cloudbuild.yaml --substitutions "_IMAGE=$IMAGE" .

echo "==> Deploying PRIVATE Cloud Run service '$SERVICE'"
gcloud run deploy "$SERVICE" --project "$PROJECT" --region "$REGION" \
  --image "$IMAGE" --no-allow-unauthenticated \
  --memory 2Gi --cpu 2 --timeout 3600 --concurrency 1 --max-instances 3

URL="$(gcloud run services describe "$SERVICE" --project "$PROJECT" --region "$REGION" --format 'value(status.url)')"

# Gen2 Functions are Cloud Run services; reuse the account assemble_video runs as.
FN_SA="$(gcloud run services describe assemble-video --project "$PROJECT" --region "$REGION" \
  --format 'value(spec.template.spec.serviceAccountName)')"
echo "==> Granting roles/run.invoker on '$SERVICE' to $FN_SA"
gcloud run services add-iam-policy-binding "$SERVICE" --project "$PROJECT" --region "$REGION" \
  --member "serviceAccount:$FN_SA" --role roles/run.invoker >/dev/null

ENV_FILE="functions/.env.dev"
touch "$ENV_FILE"
if grep -q '^ASSEMBLY_SERVICE_URL=' "$ENV_FILE"; then
  sed -i.bak "s#^ASSEMBLY_SERVICE_URL=.*#ASSEMBLY_SERVICE_URL=$URL#" "$ENV_FILE" && rm -f "$ENV_FILE.bak"
else
  printf '\nASSEMBLY_SERVICE_URL=%s\n' "$URL" >> "$ENV_FILE"
fi

echo
echo "Render service: $URL"
echo "Wrote ASSEMBLY_SERVICE_URL to $ENV_FILE (gitignored)."
echo "Next: firebase deploy --only functions --project $PROJECT"
