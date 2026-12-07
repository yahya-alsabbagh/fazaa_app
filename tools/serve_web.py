import http.server
import socketserver
import os

PORT = 8082
# مسار البناء نسبةً لجذر المشروع، يشتغل من أي مجلد
DIRECTORY = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "build", "web")

class Handler(http.server.SimpleHTTPRequestHandler):
    def __init__(self, *args, **kwargs):
        super().__init__(*args, directory=DIRECTORY, **kwargs)

    def end_headers(self):
        # Force CORS headers
        self.send_header('Access-Control-Allow-Origin', '*')
        # Force NO CACHE so users always get the latest build
        self.send_header('Cache-Control', 'no-store, no-cache, must-revalidate, max-age=0')
        self.send_header('Pragma', 'no-cache')
        self.send_header('Expires', '0')
        super().end_headers()

# Explicitly add WebAssembly MIME type for Windows registry bugs
Handler.extensions_map.update({
    '.wasm': 'application/wasm',
    '.js': 'application/javascript',
})

print(f"Serving at http://localhost:{PORT}")
with socketserver.TCPServer(("", PORT), Handler) as httpd:
    httpd.serve_forever()
