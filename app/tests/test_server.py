import http.client
import json
import sys
import threading
import unittest
from http.server import ThreadingHTTPServer
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from server import TrackingHandler


class TrackingHandlerTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.server = ThreadingHTTPServer(("127.0.0.1", 0), TrackingHandler)
        cls.thread = threading.Thread(target=cls.server.serve_forever, daemon=True)
        cls.thread.start()
        cls.port = cls.server.server_address[1]

    @classmethod
    def tearDownClass(cls):
        cls.server.shutdown()
        cls.server.server_close()
        cls.thread.join()

    def get_json(self, path):
        connection = http.client.HTTPConnection("127.0.0.1", self.port)
        connection.request("GET", path)
        response = connection.getresponse()
        status = response.status
        body = json.loads(response.read())
        connection.close()
        return status, body

    def test_health_and_readiness(self):
        self.assertEqual((200, {"status": "ok"}), self.get_json("/healthz"))
        self.assertEqual((200, {"status": "ready"}), self.get_json("/readyz"))

    def test_known_shipment(self):
        status, body = self.get_json("/api/shipments/NL-1001")
        self.assertEqual(200, status)
        self.assertEqual("NL-1001", body["tracking_id"])
        self.assertEqual("En tránsito", body["status"])

    def test_unknown_shipment_and_route(self):
        self.assertEqual(404, self.get_json("/api/shipments/NL-9999")[0])
        self.assertEqual(404, self.get_json("/missing")[0])


if __name__ == "__main__":
    unittest.main()
