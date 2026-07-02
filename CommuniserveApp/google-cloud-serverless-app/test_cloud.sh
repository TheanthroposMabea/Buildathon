#!/usr/bin/env bash

# Exit immediately if a command exits with a non-zero status
set -eo pipefail

# -------------------------------------------------------------
# Configuration Variables
# -------------------------------------------------------------
PROJECT_ID=$(gcloud config get-value project 2>/dev/null || true)

if [ -z "${PROJECT_ID}" ]; then
  echo "Error: No active project found in gcloud config. Please run 'gcloud config set project [PROJECT_ID]' first."
  exit 1
fi

BUCKET_NAME="${PROJECT_ID}-ingest-bucket"
DATASET_ID="document_metadata"
TABLE_ID="metadata_table"
TEST_FILENAME="test_cloud_upload_$(date +%s).txt"

echo "================================================================="
echo " Google Cloud Integration Verification"
echo " Project:    ${PROJECT_ID}"
echo " Bucket:     gs://${BUCKET_NAME}"
echo " File Name:  ${TEST_FILENAME}"
echo "================================================================="

# Create a sample text file locally
echo "Creating test file locally..."
cat <<EOF > "${TEST_FILENAME}"
Invoice receipt check.
This is a live integration test for our Google Cloud Run serverless application.
We want to extract keywords like receipt, invoice, and plan.
This document has several words to count.
EOF

# Upload file to GCS bucket
echo "Uploading test file to GCS bucket..."
gsutil cp "${TEST_FILENAME}" "gs://${BUCKET_NAME}/${TEST_FILENAME}"

# Wait for Pub/Sub and Cloud Run execution
echo "Upload successful. Waiting 12 seconds for processing pipeline..."
sleep 12

# Query BigQuery table to verify metadata insertion
echo "Querying BigQuery dataset for filename: ${TEST_FILENAME}..."
QUERY="SELECT filename, date, tags, word_count FROM \`${PROJECT_ID}.${DATASET_ID}.${TABLE_ID}\` WHERE filename = '${TEST_FILENAME}' LIMIT 1"

bq query --use_legacy_sql=false "${QUERY}"

# Clean up local and remote files
echo "Cleaning up local file..."
rm "${TEST_FILENAME}"

echo "Cleaning up file from GCS..."
gsutil rm "gs://${BUCKET_NAME}/${TEST_FILENAME}"

echo "================================================================="
echo " Cloud integration verification completed."
echo "================================================================="
