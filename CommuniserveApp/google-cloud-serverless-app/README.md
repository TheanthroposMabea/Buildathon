# Google Cloud Serverless Document Ingestion Pipeline

This project implements a serverless event-driven document processing pipeline on Google Cloud Platform. 

```
GCS Bucket (Upload) ──> Pub/Sub Notification ──> Cloud Run (Flask App OCR) ──> BigQuery (Metadata)
```

## Project Directory Structure

```
google-cloud-serverless-app/
├── src/
│   ├── __init__.py
│   ├── app.py              # Flask app entrypoint and routes
│   ├── processor.py        # Simulated OCR and metadata extraction engine
│   ├── gcs_helper.py       # Helper functions to read files from Cloud Storage
│   └── bq_helper.py        # Helper functions to write metadata to BigQuery
├── requirements.txt        # Python dependencies
├── Dockerfile              # Docker configuration for Cloud Run
├── deploy.sh               # gcloud CLI provisioning and deployment script
├── test_local.sh           # Script to test the Flask app locally with mock Pub/Sub events
├── test_cloud.sh           # Script to upload a real file to GCS and query BigQuery
└── README.md               # Setup and execution guide
```

---

## Local Development and Verification

You can test the application locally without having GCP credentials configured. The helpers support a local "mock mode" when `MOCK_GCP=true` is set.

### 1. Prerequisites

- Python 3.10+
- `pip` package manager
- `curl` (for testing endpoints)

### 2. Setup Dependencies

Install requirements locally:

```bash
pip install -r requirements.txt
```

### 3. Run Automated Local Test

The local script runs the Flask server on port `8080`, creates a mock file with relevant text tags, triggers the pipeline endpoint using a mock Pub/Sub envelope, checks output logs, and stops the server when complete.

Run it in your shell:

```bash
chmod +x test_local.sh
./test_local.sh
```

---

## Cloud Deployment

Deploy the entire pipeline onto Google Cloud Platform with a single command. The deployment script uses secure, authenticated push endpoints for Pub/Sub.

### 1. Prerequisites

- [Google Cloud SDK (gcloud CLI)](https://cloud.google.com/sdk/docs/install) installed.
- Logged in and authorized:
  ```bash
  gcloud auth login
  ```
- Target GCP project ID set as active config:
  ```bash
  gcloud config set project YOUR_PROJECT_ID
  ```

### 2. Provision and Deploy

Execute the deployment script:

```bash
chmod +x deploy.sh
./deploy.sh
```

The script will automatically:
1. Enable GCP APIs (Storage, Pub/Sub, BigQuery, Cloud Run, Artifact Registry).
2. Create the GCS Bucket `gs://[PROJECT_ID]-ingest-bucket`.
3. Create the Pub/Sub topic `file-uploads`.
4. Create the BigQuery dataset `document_metadata` and table `metadata_table`.
5. Build and deploy the Flask App to Cloud Run (with authentication required).
6. Bind IAM permissions allowing the Pub/Sub Invoker Service Account to invoke your Cloud Run URL.
7. Create a push subscription pointing to Cloud Run using the invoker Service Account.
8. Connect the GCS bucket upload events to your Pub/Sub topic.

---

## Cloud Verification

Once deployed, you can verify the pipeline in GCP using:

```bash
chmod +x test_cloud.sh
./test_cloud.sh
```

This script will:
1. Create a temporary text file with sample tags.
2. Upload the file to your GCP bucket (`gsutil cp`).
3. Wait 12 seconds for the event notification, Pub/Sub delivery, and Cloud Run execution.
4. Run a BigQuery SQL query to pull the extracted metadata rows to prove it processed correctly.
5. Clean up both local and remote test files.
