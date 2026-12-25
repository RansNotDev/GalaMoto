"""Serve only GalaMoto maps to an attached Android device through USB."""
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path
from subprocess import run
import sys

root = Path(sys.argv[1]).resolve()
files = {'/' + name: root / name for name in ('bulacan.gmap', 'calabarzon.gmap')}
files.update({'/'+f.name:f for f in root.glob('cavite[A-E][1-5].gmap') if not f.is_symlink()})
port = 18745
endpoint = f'tcp:{port}'

class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        file = files.get(self.path)
        if not file or not file.is_file():
            self.send_error(404)
            return
        body = file.read_bytes()
        self.send_response(200)
        self.send_header('Content-Type', 'application/octet-stream')
        self.send_header('Content-Length', str(len(body)))
        self.end_headers()
        self.wfile.write(body)

with HTTPServer(('127.0.0.1', port), Handler) as server:
    run(['adb', '-d', 'reverse', '--no-rebind', endpoint, endpoint], check=True)
    try:
        print('Ready. Open GalaMoto > Plan > Offline maps. Ctrl+C to stop.', flush=True)
        if '--once' in sys.argv:
            server.timeout = 100
            server.handle_request()
        else:
            server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        run(['adb', '-d', 'reverse', '--remove', endpoint])
