import datetime
import re
import logging
from typing import Dict, List, Any

logger = logging.getLogger(__name__)

# A list of common business and document keywords to look for to simulate OCR categorization
KEYWORDS = [
    "invoice", "receipt", "report", "agreement", "contract", "resume", 
    "project", "meeting", "code", "log", "finance", "health", "personal",
    "confidential", "schedule", "plan", "proposal", "memo"
]

def process_file_content(filename: str, file_bytes: bytes) -> Dict[str, Any]:
    """
    Simulates an OCR engine. Extracts text (or decodes UTF-8), calculates word count,
    and identifies tags based on keywords found within the text.
    """
    logger.info(f"Processing content for file: {filename}")
    
    # 1. Decode text or simulate OCR for binary formats
    content_text = ""
    try:
        content_text = file_bytes.decode("utf-8")
        logger.info("Successfully decoded file content as UTF-8 text.")
    except UnicodeDecodeError:
        logger.info("File contains binary data. Simulating OCR text extraction...")
        # Create a mock text content based on the filename to simulate OCR results
        clean_name = re.sub(r'[^a-zA-Z0-9]', ' ', filename.lower())
        content_text = f"Simulated OCR text content extracted from binary file '{filename}'. Contains keywords like invoice, receipt, or agreement, and details about project schedules."

    # 2. Count words using regex
    words = re.findall(r'\b\w+\b', content_text.lower())
    word_count = len(words)

    # 3. Determine tags based on keywords present in the content
    tags = []
    content_lower = content_text.lower()
    for keyword in KEYWORDS:
        if keyword in content_lower:
            tags.append(keyword)
            
    # Include the file extension as a tag
    if "." in filename:
        ext = filename.split(".")[-1].lower()
        if ext and len(ext) <= 5: # exclude weird extensions
            tags.append(ext)

    # Ensure we always have at least one fallback tag
    if not tags:
        tags.append("document")

    # Deduplicate and sort tags
    tags = sorted(list(set(tags)))

    metadata = {
        "filename": filename,
        "date": datetime.datetime.now(datetime.timezone.utc).isoformat().replace("+00:00", "Z"),
        "tags": tags,
        "word_count": word_count
    }
    
    logger.info(f"Successfully processed. Metadata extracted: {metadata}")
    return metadata
