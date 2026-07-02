import os
from google.cloud import storage
import logging

logger = logging.getLogger(__name__)

def download_blob_to_memory(bucket_name: str, blob_name: str) -> bytes:
    """
    Downloads a blob from the bucket to memory as bytes.
    Supports a mock mode for local testing if MOCK_GCP=true.
    """
    if os.environ.get("MOCK_GCP", "false").lower() == "true":
        logger.info(f"[MOCK] Downloading blob '{blob_name}' from bucket '{bucket_name}'...")
        # Check if the file exists locally under mock storage directory or current directory
        mock_storage_dir = os.environ.get("MOCK_STORAGE_DIR", "mock_storage")
        local_path = os.path.join(mock_storage_dir, blob_name)
        
        if os.path.exists(local_path):
            logger.info(f"[MOCK] Found local file at {local_path}, reading content.")
            with open(local_path, "rb") as f:
                return f.read()
        
        # Default mock response if local file doesn't exist
        logger.info(f"[MOCK] Local mock file not found at {local_path}. Generating dummy text.")
        dummy_content = f"This is mock content for a file named '{blob_name}' from bucket '{bucket_name}'. It contains some words to count."
        return dummy_content.encode("utf-8")

    try:
        logger.info(f"Downloading blob '{blob_name}' from bucket '{bucket_name}'...")
        storage_client = storage.Client()
        bucket = storage_client.bucket(bucket_name)
        blob = bucket.blob(blob_name)
        content = blob.download_as_bytes()
        logger.info(f"Successfully downloaded {len(content)} bytes.")
        return content
    except Exception as e:
        logger.error(f"Failed to download blob '{blob_name}' from bucket '{bucket_name}': {e}")
        raise e
