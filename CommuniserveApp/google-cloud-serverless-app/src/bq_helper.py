import os
from google.cloud import bigquery
import logging

logger = logging.getLogger(__name__)

def insert_metadata_row(dataset_id: str, table_id: str, metadata: dict):
    """
    Inserts a single row of metadata into the specified BigQuery table.
    Supports a mock mode for local testing if MOCK_GCP=true.
    """
    if os.environ.get("MOCK_GCP", "false").lower() == "true":
        logger.info(f"[MOCK] Inserting row into BigQuery table '{dataset_id}.{table_id}':")
        logger.info(f"[MOCK] Row content: {metadata}")
        return True

    try:
        logger.info("Initializing BigQuery client...")
        client = bigquery.Client()
        
        # Construct the full table path. If dataset_id already contains the project, use it directly.
        # Otherwise, prefix with the client's project ID.
        if "." in dataset_id:
            table_ref = f"{dataset_id}.{table_id}"
        else:
            table_ref = f"{client.project}.{dataset_id}.{table_id}"
            
        logger.info(f"Inserting row into BigQuery table: {table_ref}")
        errors = client.insert_rows_json(table_ref, [metadata])
        
        if errors:
            logger.error(f"BigQuery insert_rows_json returned errors: {errors}")
            raise Exception(f"BigQuery insertion errors: {errors}")
            
        logger.info("BigQuery insertion succeeded.")
        return True
    except Exception as e:
        logger.error(f"Failed to write metadata row to BigQuery: {e}")
        raise e
