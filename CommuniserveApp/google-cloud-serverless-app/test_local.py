import os
import shutil
import unittest
import json
import base64

# Set environment variables for mocking BEFORE importing app
os.environ["MOCK_GCP"] = "true"
os.environ["MOCK_STORAGE_DIR"] = "mock_storage_test"
os.environ["BIGQUERY_DATASET"] = "mock_dataset"
os.environ["BIGQUERY_TABLE"] = "mock_table"

from src.app import app

class LocalPipelineTestCase(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        # Create mock storage directory and test file
        os.makedirs("mock_storage_test", exist_ok=True)
        cls.test_content = (
            "Invoice #INV-2026-001\n"
            "This is a test document for project alpha.\n"
            "We had a meeting and wrote some code report."
        )
        with open("mock_storage_test/sample.txt", "w", encoding="utf-8") as f:
            f.write(cls.test_content)

    @classmethod
    def tearDownClass(cls):
        # Clean up mock storage directory
        if os.path.exists("mock_storage_test"):
            shutil.rmtree("mock_storage_test")

    def setUp(self):
        self.client = app.test_client()

    def test_healthz(self):
        """Test the health check endpoint."""
        response = self.client.get("/healthz")
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.data.decode("utf-8"), "OK")

    def test_pubsub_pipeline(self):
        """Test sending a mock Pub/Sub envelope to the Flask route."""
        # GCS notification event payload
        payload_data = {"bucket": "mock-bucket", "name": "sample.txt"}
        payload_bytes = json.dumps(payload_data).encode("utf-8")
        data_b64 = base64.b64encode(payload_bytes).decode("utf-8")

        envelope = {
            "message": {
                "data": data_b64,
                "messageId": "1234567890",
                "attributes": {
                    "eventType": "OBJECT_FINALIZE"
                }
            }
        }

        # Send post request to Flask client
        response = self.client.post(
            "/",
            data=json.dumps(envelope),
            content_type="application/json"
        )

        self.assertEqual(response.status_code, 200)
        res_json = json.loads(response.data.decode("utf-8"))
        self.assertEqual(res_json.get("status"), "success")
        self.assertEqual(res_json.get("processed_file"), "sample.txt")

if __name__ == "__main__":
    unittest.main()
