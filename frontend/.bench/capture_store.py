"""Record store that writes every request to disk and holds nothing. Benchmark only."""
import json, os, sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
out = sys.argv[1]; port = int(sys.argv[2])
os.makedirs(out, exist_ok=True)
n = [0]
class H(BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def _send(self, status, body, ctype='application/json'):
        b = body.encode(); self.send_response(status); self.send_header('content-type', ctype)
        self.send_header('content-length', str(len(b))); self.end_headers(); self.wfile.write(b)
    def do_GET(self):
        self._send(200, str(port), 'text/plain')
    def do_POST(self):
        body = self.rfile.read(int(self.headers.get('content-length') or 0))
        n[0] += 1
        name = self.path.strip('/').replace('/', '_')
        with open(os.path.join(out, '%05d-%s.json' % (n[0], name)), 'wb') as f: f.write(body)
        if self.path.endswith('/query'): return self._send(200, json.dumps({'runs': [], 'writes': 'bench'}))
        if self.path.endswith('/run-part'): return self._send(404, json.dumps({'error': 'no such part'}))
        if self.path.endswith('/save-run-part'): return self._send(200, json.dumps({'saved': True}))
        self._send(200, json.dumps({'saved': 1, 'held': 0}))
ThreadingHTTPServer(('127.0.0.1', port), H).serve_forever()
