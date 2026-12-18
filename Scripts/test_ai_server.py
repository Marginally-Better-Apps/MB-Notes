#!/usr/bin/env python3
"""Local AI fixture and Gala report receiver for optimized interaction tests."""
import argparse
from datetime import datetime, timezone
import json
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from threading import Lock, Thread
from time import monotonic, sleep
from urllib.parse import parse_qs, urlparse
from uuid import uuid4


class Handler(BaseHTTPRequestHandler):
    lifecycle = {}
    lifecycle_lock = Lock()

    def log_message(self, format, *args):
        # These fixture endpoints need no request logging or user text.
        pass

    @classmethod
    def set_lifecycle(cls, model, **values):
        with cls.lifecycle_lock:
            if model not in cls.lifecycle and len(cls.lifecycle) >= 64:
                del cls.lifecycle[next(iter(cls.lifecycle))]
            cls.lifecycle.setdefault(model, {}).update(values)

    def do_GET(self):
        parsed = urlparse(self.path)
        if parsed.path == '/lifecycle':
            model = parse_qs(parsed.query).get('model', [''])[0]
            with self.lifecycle_lock:
                state = dict(self.lifecycle.get(model, {}))
            body = json.dumps(state).encode()
            self.send_response(200)
            self.send_header('Content-Type', 'application/json')
            self.send_header('Content-Length', str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            return
        if self.path.rstrip('/') == '/v1/models':
            body = json.dumps({'object': 'list', 'data': [{'id': 'fixture', 'object': 'model'}]}).encode()
            self.send_response(200)
            self.send_header('Content-Type', 'application/json')
            self.send_header('Content-Length', str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            return
        if self.path != '/health':
            self.send_error(404)
            return
        self.send_response(200)
        self.end_headers()
        self.wfile.write(b'ai-fixture-ready')

    def do_POST(self):
        request = json.loads(self.rfile.read(int(self.headers['Content-Length'])))
        assert request['stream'] is True
        assert request['messages'][-1]['role'] == 'user'
        if request.get('model', '').startswith('fixture-cancel-'):
            self.stream_until_cancelled(request['model'])
            return
        reply = 'Fixture overview: Notes explain how plants convert sunlight into energy.'
        event = {'choices': [{'delta': {'content': reply}}]}
        payload = ('data: ' + json.dumps(event) + '\n\ndata: [DONE]\n\n').encode()
        self.send_response(200)
        self.send_header('Content-Type', 'text/event-stream')
        self.send_header('Content-Length', str(len(payload)))
        self.end_headers()
        self.wfile.write(payload)

    def stream_until_cancelled(self, model):
        # One real content chunk proves the app consumed the stream. Heartbeats
        # keep writes flowing so a closed URLSession request becomes observable.
        self.set_lifecycle(model, started=False, cancelled=False, completed=False)
        self.send_response(200)
        self.send_header('Content-Type', 'text/event-stream')
        self.send_header('Connection', 'close')
        self.end_headers()
        try:
            event = {'choices': [{'delta': {'content': 'Fixture request is still running.'}}]}
            self.wfile.write(('data: ' + json.dumps(event) + '\n\n').encode())
            self.wfile.flush()
            self.set_lifecycle(model, started=True)
            deadline = monotonic() + 30
            while monotonic() < deadline:
                self.wfile.write(b': ' + b'.' * 1024 + b'\n\n')
                self.wfile.flush()
                sleep(0.2)
            event = {'choices': [{'delta': {'content': ' Fixture late answer.'}}]}
            self.wfile.write(('data: ' + json.dumps(event) + '\n\ndata: [DONE]\n\n').encode())
            self.wfile.flush()
            self.set_lifecycle(model, completed=True)
        except (BrokenPipeError, ConnectionResetError):
            self.set_lifecycle(model, cancelled=True)
        finally:
            self.close_connection = True


class ReportHandler(BaseHTTPRequestHandler):
    report_directory = None
    # XCTest accessibility tracing is verbose even in a healthy app. Reserve
    # space for both sequential device suites while bounding a runaway loop.
    log_limit = 12 * 1024 * 1024 * 1024
    log_bytes = 0
    log_lock = Lock()

    def do_GET(self):
        if self.path != '/health':
            self.send_error(404)
            return
        self.send_response(200)
        self.end_headers()
        self.wfile.write(b'report-receiver-ready')

    def do_POST(self):
        parsed = urlparse(self.path)
        kind = parse_qs(parsed.query).get('kind', [''])[0]
        if parsed.path != '/report' or kind not in {'log', 'screenshot', 'crash'}:
            self.send_error(400, 'Unknown report kind')
            return
        body = self.rfile.read(int(self.headers['Content-Length']))
        if not body or kind == 'screenshot' and not body.startswith(b'\x89PNG\r\n\x1a\n'):
            self.send_error(400, 'Empty or invalid report')
            return
        suffix = '.png' if kind == 'screenshot' else '.log' if kind == 'log' else '.json'
        if kind == 'log':
            with self.log_lock:
                if body.count(b'AttributeGraph: cycle detected') >= 10:
                    marker = self.report_directory / 'attribute-cycle.log'
                    if not marker.exists():
                        marker.write_bytes(body[:16384])
                type(self).log_bytes += len(body)
                if self.log_bytes > self.log_limit:
                    marker = self.report_directory / 'capture-overflow.json'
                    if not marker.exists():
                        marker.write_text(json.dumps({'logLimitBytes': self.log_limit, 'reason': 'Captured output exceeded the gate limit'}) + '\n')
                    self.send_response(204)
                    self.end_headers()
                    return
        stamp = datetime.now(timezone.utc).strftime('%Y%m%dT%H%M%S.%fZ')
        name = f'{stamp}-{kind}-{uuid4().hex[:8]}{suffix}'
        (self.report_directory / name).write_bytes(body)
        self.send_response(204)
        self.end_headers()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--report-directory', type=Path, required=True)
    arguments = parser.parse_args()
    arguments.report_directory.mkdir(parents=True, exist_ok=True)
    ReportHandler.report_directory = arguments.report_directory
    # Bind both ports before serving either one. A conflict fails startup clearly.
    ai_server = ThreadingHTTPServer(('127.0.0.1', 18766), Handler)
    report_server = ThreadingHTTPServer(('127.0.0.1', 8765), ReportHandler)
    Thread(target=ai_server.serve_forever, daemon=True).start()
    print('AI fixture and Gala report receiver ready', flush=True)
    report_server.serve_forever()


if __name__ == '__main__':
    main()
