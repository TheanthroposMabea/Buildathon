import os
import base64
import json
import logging
from flask import Flask, request, jsonify

from src.gcs_helper import download_blob_to_memory
from src.processor import process_file_content
from src.bq_helper import insert_metadata_row

# Configure logging
logging.basicConfig(level=logging.INFO)
logger = logging.getLogger(__name__)

app = Flask(__name__)

# Load configurations from environment variables
DATASET_ID = os.environ.get("BIGQUERY_DATASET", "document_metadata")
TABLE_ID = os.environ.get("BIGQUERY_TABLE", "metadata_table")

@app.route("/", methods=["POST"])
def handle_pubsub_message():
    """
    HTTP POST handler for Pub/Sub push messages.
    """
    envelope = request.get_json()
    if not envelope:
        logger.error("No JSON payload received in request.")
        return "Bad Request: Missing JSON envelope", 400

    if not isinstance(envelope, dict) or "message" not in envelope:
        logger.error("Invalid Pub/Sub message structure (missing 'message' key).")
        return "Bad Request: Invalid Pub/Sub message format", 400

    pubsub_message = envelope["message"]
    
    # Check attributes for event type if present
    attributes = pubsub_message.get("attributes", {})
    event_type = attributes.get("eventType")
    
    # We only process OBJECT_FINALIZE (file creation/upload) events
    # If the attribute isn't set, we will check the message payload
    if event_type and event_type != "OBJECT_FINALIZE":
        logger.info(f"Skipping event type: {event_type} (only processing OBJECT_FINALIZE)")
        return "Skipped non-finalize event", 200

    # Retrieve base64 encoded data
    data_b64 = pubsub_message.get("data")
    if not data_b64:
        logger.error("Empty message data received.")
        return "Bad Request: Empty message data", 400

    try:
        # Decode base64 GCS event data
        decoded_bytes = base64.b64decode(data_b64)
        gcs_event = json.loads(decoded_bytes.decode("utf-8"))
        logger.info(f"Received GCS event metadata: {json.dumps(gcs_event)}")
    except Exception as e:
        logger.error(f"Failed to decode base64 message data: {e}")
        return "Bad Request: Could not decode base64 payload", 400

    bucket_name = gcs_event.get("bucket")
    file_name = gcs_event.get("name")

    if not bucket_name or not file_name:
        logger.error(f"Missing bucket or name in GCS event data: bucket={bucket_name}, name={file_name}")
        return "Bad Request: Missing GCS object properties", 400

    # Skip directory creation events (directories in GCS end with '/')
    if file_name.endswith("/"):
        logger.info(f"Skipping folder placeholder: {file_name}")
        return "Skipped folder creation", 200

    try:
        # 1. Download file from GCS
        file_bytes = download_blob_to_memory(bucket_name, file_name)
        
        # 2. Extract metadata via simulated OCR
        metadata = process_file_content(file_name, file_bytes)
        
        # 3. Insert metadata row into BigQuery
        insert_metadata_row(DATASET_ID, TABLE_ID, metadata)
        
        logger.info(f"Successfully processed pipeline for {file_name}")
        return jsonify({"status": "success", "processed_file": file_name}), 200

    except Exception as e:
        logger.exception(f"Pipeline execution failed for file '{file_name}' from bucket '{bucket_name}': {e}")
        # Return 500 error so Pub/Sub can retry the message if it was a transient failure
        return f"Internal Server Error: {str(e)}", 500

@app.route("/healthz", methods=["GET"])
def health_check():
    """Simple health check endpoint."""
    return "OK", 200

if __name__ == "__main__":
    port = int(os.environ.get("PORT", 8080))
    app.run(host="0.0.0.0", port=port)
