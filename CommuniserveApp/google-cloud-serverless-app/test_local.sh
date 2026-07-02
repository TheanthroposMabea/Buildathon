#!/usr/bin/env bash

# Exit immediately if a command exits with a non-zero status
set -eo pipefail

echo "================================================================="
echo " Local Verification Script for Serverless Processor"
echo "================================================================="

# Create mock storage folder if not exists
MOCK_DIR="mock_storage"
mkdir -p "${MOCK_DIR}"

# Create a sample text file with tags we want to extract
TEST_FILE="${MOCK_DIR}/sample.txt"
cat <<EOF > "${TEST_FILE}"
Invoice #INV-2026-991
Project Alpha Status Update Report
We had an executive meeting today to discuss the project scheduling and code deployment plans.
Everything looks good and the budget report was approved.
EOF

echo "Created local mock file at: ${TEST_FILE}"

# Setup local environment variables for the test run
export MOCK_GCP="true"
export MOCK_STORAGE_DIR="${MOCK_DIR}"
export BIGQUERY_DATASET="mock_dataset"
export BIGQUERY_TABLE="mock_table"
export PORT="8080"

# Kill any existing process on port 8080
if command -v lsof >/dev/null 2>&1; then
  PID=$(lsof -t -i:8080 || true)
  if [ -not -z "${PID}" ]; then
    echo "Stopping existing process running on port 8080 (PID ${PID})..."
    kill -9 "${PID}" || true
  fi
fi

# Run the Flask app in the background
echo "Starting Flask app in background..."
python -m src.app &
APP_PID=$!

# Ensure background process is terminated on exit
trap 'echo "Stopping Flask app..."; kill -9 $APP_PID 2>/dev/null || true' EXIT

# Wait a brief moment for Flask to initialize
sleep 2

# Verify health endpoint
echo "Checking healthz endpoint..."
curl -s -f http://localhost:8080/healthz > /dev/null
echo "App is healthy!"

# Base64 of: {"bucket": "mock-bucket", "name": "sample.txt"}
# payload: eyJidWNrZXQiOiAibW9jay1idWNrZXQiLCAibmFtZSI6ICJzYW1wbGUudHh0In0=
MOCK_DATA="eyJidWNrZXQiOiAibW9jay1idWNrZXQiLCAibmFtZSI6ICJzYW1wbGUudHh0In0="

echo "Sending mock Pub/Sub payload..."
RESPONSE=$(curl -s -X POST \
  -H "Content-Type: application/json" \
  -d "{
    \"message\": {
      \"data\": \"${MOCK_DATA}\",
      \"messageId\": \"1234567890\",
      \"attributes\": {
        \"eventType\": \"OBJECT_FINALIZE\"
      }
    }
  }" \
  http://localhost:8080/)

echo "Received Response:"
echo "${RESPONSE}"

# Check for success in response
if echo "${RESPONSE}" | grep -q "success"; then
  echo "SUCCESS: Local processing integration test passed!"
else
  echo "FAILURE: Local processing failed."
  exit 1
fi
