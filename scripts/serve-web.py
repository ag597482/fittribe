#!/usr/bin/env python3
"""Serve the local release build without stale browser caches (development only)."""
import argparse
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

class FreshBuildHandler(SimpleHTTPRequestHandler):
    def send_head(self):
        # Development builds may replace files while an existing tab is open.
        for name in ('If-Modified-Since','If-None-Match'):
            if name in self.headers:
                del self.headers[name]
        return super().send_head()

    def end_headers(self):
        self.send_header('Cache-Control','no-store')
        super().end_headers()

parser=argparse.ArgumentParser(description=__doc__)
parser.add_argument('--port',type=int,required=True)
args=parser.parse_args()
root=Path(__file__).resolve().parents[1]/'frontend/build/web'
if not (root/'index.html').is_file():
    parser.error('Build the app first with make web-build')
print(f'FitTribe local preview: http://127.0.0.1:{args.port}',flush=True)
ThreadingHTTPServer(('127.0.0.1',args.port),partial(FreshBuildHandler,directory=str(root))).serve_forever()
