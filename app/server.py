import json
import os
import re
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer


SHIPMENTS = {
    "NL-1001": {
        "tracking_id": "NL-1001",
        "status": "En tránsito",
        "estimated_delivery": "2026-12-12",
    }
}


class TrackingHandler(BaseHTTPRequestHandler):
    def _respond(self, status, payload):
        body = json.dumps(payload, ensure_ascii=False).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        if self.path == "/healthz":
            self._respond(200, {"status": "ok"})
            return
        if self.path == "/readyz":
            self._respond(200, {"status": "ready"})
            return

        match = re.fullmatch(r"/api/shipments/([A-Za-z0-9-]+)", self.path)
        if match:
            shipment = SHIPMENTS.get(match.group(1))
            if shipment:
                self._respond(200, shipment)
            else:
                self._respond(404, {"error": "Envío no encontrado"})
            return

        self._respond(404, {"error": "Ruta no encontrada"})

    def log_message(self, fmt, *args):
        print("%s - %s" % (self.address_string(), fmt % args))


def run():
    port = int(os.environ.get("PORT", "8080"))
    server = ThreadingHTTPServer(("0.0.0.0", port), TrackingHandler)
    print("Tracking service listening on port %d" % port)
    server.serve_forever()


if __name__ == "__main__":
    run()
