#!/usr/bin/env bash

# Exit immediately if a command exits with a non-zero status
set -eo pipefail

# -------------------------------------------------------------
# Configuration Variables
# -------------------------------------------------------------
# Retrieve current gcloud project, error if not set
PROJECT_ID=$(gcloud config get-value project 2>/dev/null || true)

if [ -z "${PROJECT_ID}" ]; then
  echo "Error: No active project found in gcloud config. Please run 'gcloud config set project [PROJECT_ID]' first."
  exit 1
fi

REGION="us-central1"
BUCKET_NAME="${PROJECT_ID}-ingest-bucket"
TOPIC_NAME="file-uploads"
SUBSCRIPTION_NAME="metadata-processor-subscription"
DATASET_ID="document_metadata"
TABLE_ID="metadata_table"
SERVICE_NAME="metadata-processor"

echo "================================================================="
echo " Deploying Google Cloud Serverless App"
echo " Project:      ${PROJECT_ID}"
echo " Region:       ${REGION}"
echo " Ingest GCS:   gs://${BUCKET_NAME}"
echo " Pub/Sub Topic: ${TOPIC_NAME}"
echo " BigQuery:     ${DATASET_ID}.${TABLE_ID}"
echo " Cloud Run:    ${SERVICE_NAME}"
echo "================================================================="

# -------------------------------------------------------------
# 1. Enable Required APIs
# -------------------------------------------------------------
echo "Enabling GCP Service APIs..."
gcloud services enable \
  storage.googleapis.com \
  pubsub.googleapis.com \
  run.googleapis.com \
  bigquery.googleapis.com \
  artifactregistry.googleapis.com

# Get Project Number for IAM bindings
PROJECT_NUMBER=$(gcloud projects describe "${PROJECT_ID}" --format="value(projectNumber)")

# -------------------------------------------------------------
# 2. Setup BigQuery Dataset & Table
# -------------------------------------------------------------
echo "Checking BigQuery Dataset: ${DATASET_ID}..."
if ! bq show "${PROJECT_ID}:${DATASET_ID}" &>/dev/null; then
  echo "Creating BigQuery Dataset..."
  bq mk --location="${REGION}" --dataset "${PROJECT_ID}:${DATASET_ID}"
else
  echo "BigQuery Dataset already exists."
fi

echo "Checking BigQuery Table: ${DATASET_ID}.${TABLE_ID}..."
if ! bq show "${PROJECT_ID}:${DATASET_ID}.${TABLE_ID}" &>/dev/null; then
  echo "Creating BigQuery Table with Schema..."
  # Define schema as inline JSON
  cat <<EOF > schema.json
[
  {"name": "filename", "type": "STRING", "mode": "REQUIRED", "description": "Name of the uploaded file"},
  {"name": "date", "type": "TIMESTAMP", "mode": "REQUIRED", "description": "Timestamp when metadata was processed"},
  {"name": "tags", "type": "STRING", "mode": "REPEATED", "description": "Keywords extracted from content"},
  {"name": "word_count", "type": "INTEGER", "mode": "REQUIRED", "description": "Calculated number of words"}
]
EOF
  bq mk --table "${PROJECT_ID}:${DATASET_ID}.${TABLE_ID}" schema.json
  rm schema.json
else
  echo "BigQuery Table already exists."
fi

# -------------------------------------------------------------
# 3. Setup GCS Bucket
# -------------------------------------------------------------
echo "Checking GCS Bucket: gs://${BUCKET_NAME}..."
if ! gsutil ls -b "gs://${BUCKET_NAME}" &>/dev/null; then
  echo "Creating GCS Bucket..."
  gsutil mb -l "${REGION}" "gs://${BUCKET_NAME}"
else
  echo "GCS Bucket already exists."
fi

# -------------------------------------------------------------
# 4. Setup Pub/Sub Topic
# -------------------------------------------------------------
echo "Checking Pub/Sub Topic: ${TOPIC_NAME}..."
if ! gcloud pubsub topics describe "${TOPIC_NAME}" &>/dev/null; then
  echo "Creating Pub/Sub Topic..."
  gcloud pubsub topics create "${TOPIC_NAME}"
else
  echo "Pub/Sub Topic already exists."
fi

# -------------------------------------------------------------
# 5. Build and Deploy Cloud Run Service
# -------------------------------------------------------------
echo "Deploying Cloud Run service: ${SERVICE_NAME}..."
# Deploy with no-allow-unauthenticated for security
gcloud run deploy "${SERVICE_NAME}" \
  --source . \
  --region "${REGION}" \
  --no-allow-unauthenticated \
  --set-env-vars "BIGQUERY_DATASET=${DATASET_ID},BIGQUERY_TABLE=${TABLE_ID}"

# Extract deployed Cloud Run URL
SERVICE_URL=$(gcloud run services describe "${SERVICE_NAME}" --region "${REGION}" --format="value(status.url)")
echo "Cloud Run URL: ${SERVICE_URL}"

# -------------------------------------------------------------
# 6. Setup Authenticated Pub/Sub Subscription
# -------------------------------------------------------------
# Create a Service Account for Pub/Sub to sign push tokens
SA_NAME="pubsub-invoker-sa"
SA_EMAIL="${SA_NAME}@${PROJECT_ID}.iam.gserviceaccount.com"

echo "Checking Service Account: ${SA_EMAIL}..."
if ! gcloud iam service-accounts describe "${SA_EMAIL}" &>/dev/null; then
  echo "Creating Service Account for Pub/Sub invocation..."
  gcloud iam service-accounts create "${SA_NAME}" --display-name "Pub/Sub Invoker Service Account"
else
  echo "Service Account already exists."
fi

# Allow Pub/Sub Service Agent to create auth tokens
echo "Binding Project IAM permissions for Service Account Token Creator..."
gcloud projects add-iam-policy-binding "${PROJECT_ID}" \
  --member="serviceAccount:service-${PROJECT_NUMBER}@gcp-sa-pubsub.iam.gserviceaccount.com" \
  --role="roles/iam.serviceAccountTokenCreator" \
  --no-user-output-enabled

# Allow SA to invoke Cloud Run
echo "Binding Cloud Run IAM permissions for Invoker..."
gcloud run services add-iam-policy-binding "${SERVICE_NAME}" \
  --region "${REGION}" \
  --member="serviceAccount:${SA_EMAIL}" \
  --role="roles/run.invoker" \
  --no-user-output-enabled

# Create Pub/Sub subscription pushing to Cloud Run with OIDC token authentication
echo "Checking Pub/Sub Subscription: ${SUBSCRIPTION_NAME}..."
if ! gcloud pubsub subscriptions describe "${SUBSCRIPTION_NAME}" &>/dev/null; then
  echo "Creating Pub/Sub Subscription..."
  gcloud pubsub subscriptions create "${SUBSCRIPTION_NAME}" \
    --topic "${TOPIC_NAME}" \
    --push-endpoint "${SERVICE_URL}" \
    --push-auth-service-account "${SA_EMAIL}"
else
  echo "Pub/Sub Subscription already exists."
  # Update push endpoint in case it changed
  gcloud pubsub subscriptions update "${SUBSCRIPTION_NAME}" \
    --push-endpoint "${SERVICE_URL}" \
    --push-auth-service-account "${SA_EMAIL}"
fi

# -------------------------------------------------------------
# 7. Connect GCS to Pub/Sub via Notifications
# -------------------------------------------------------------
echo "Checking GCS Bucket notifications..."
if ! gsutil notification list "gs://${BUCKET_NAME}" 2>/dev/null | grep -q "${TOPIC_NAME}"; then
  echo "Creating GCS Bucket notification to Pub/Sub topic..."
  gsutil notification create -t "${TOPIC_NAME}" -f json "gs://${BUCKET_NAME}"
else
  echo "GCS Bucket notification is already configured."
fi

echo "================================================================="
echo " Deployment Complete!"
echo " Ingest files by uploading to: gs://${BUCKET_NAME}"
echo " Monitor Cloud Run logs via GCP console."
echo "================================================================="
