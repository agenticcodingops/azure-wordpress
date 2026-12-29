"""Run plan-only suites against a local Cloudflare API fixture."""

import argparse
import json
import os
import subprocess
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, urlsplit


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--terraform", default="terraform")
    parser.add_argument("--module", default="modules/cloudflare")
    args = parser.parse_args()
    zone_ids = {
        "example.com": "00000000000000000000000000000001",
        "example.co.uk": "00000000000000000000000000000002",
    }
    requests = []
    unexpected = []

    example = Path(args.module).resolve().parent.name == "examples"

    class ZonesHandler(BaseHTTPRequestHandler):
        def do_GET(self):
            url = urlsplit(self.path)
            if example and url.path == "/ips":
                self.send_json({"success": True, "result": {
                    "ipv4_cidrs": ["192.0.2.0/24"], "ipv6_cidrs": ["2001:db8::/32"],
                }})
                return
            query = parse_qs(url.query)
            name = query.get("name", [""])[0]
            if url.path != "/zones" or name not in zone_ids:
                unexpected.append((self.command, self.path))
                self.send_error(400, "Unexpected fixture request")
                return
            requests.append(self.path)
            page = int(query.get("page", ["1"])[0])
            zones = [{"id": zone_ids[name], "name": name}] if page == 1 else []
            self.send_json({
                "success": True,
                "errors": [],
                "messages": [],
                "result": zones,
                "result_info": {"page": page, "per_page": 20, "count": len(zones), "total_count": 1, "total_pages": 1},
            })

        def send_json(self, payload):
            body = json.dumps(payload).encode()
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def do_POST(self):
            unexpected.append((self.command, self.path))
            self.send_error(405, "Only fixture reads are allowed")

        do_PUT = do_PATCH = do_DELETE = do_POST

        def log_message(self, format, *args):
            pass

    # Match the literal base_url in behavior.tftest.hcl. A busy port fails before
    # Terraform starts; neither endpoint falls back to the public API.
    with ThreadingHTTPServer(("127.0.0.1", 18765), ZonesHandler) as server:
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        env = os.environ.copy()
        for name in ("CLOUDFLARE_API_TOKEN", "CLOUDFLARE_API_KEY", "CLOUDFLARE_EMAIL", "CLOUDFLARE_API_USER_SERVICE_KEY"):
            env.pop(name, None)
        try:
            result = subprocess.run([
                args.terraform, f"-chdir={args.module}",
                "test", "-test-directory=test-suites",
            ], env=env, check=False)
        finally:
            server.shutdown()
            thread.join()

    if unexpected or not requests:
        print(f"Zone fixture failed: {len(requests)} lookups, unexpected requests: {unexpected}", flush=True)
        return 1
    print(f"Zone fixture served {len(requests)} local lookups.", flush=True)
    return result.returncode


if __name__ == "__main__":
    raise SystemExit(main())
