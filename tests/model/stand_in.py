#!/usr/bin/env python3
"""A stand-in for the model behind AI assist, on this Mac only: `stand_in.py <port> [seconds]`.

It answers a few pinyin after a moment (or so many seconds), always the same, so that checks can tell where its readings go
(LUMA_AI_BASE_URL=http://127.0.0.1:<port> LUMA_AI_KEY=x)."""
import json
import re
import sys
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

KNOWN = {
    'xianxingdaishushiheshi': ['线性代数是何时', '线性代数是合适'],
    'shijian': ['实践', '时间', '事件簿'],
    'shejizhegejiemian': ['涉及这个界面'],
    'yueguang': ['月光', '阅光', '悦广'],
    'nihao': ['你好'],
}


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_HEAD(self):
        self.send_response(200)
        self.end_headers()

    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers['Content-Length'])))
        asked = re.search(r'拼音：(\w+)', body['messages'][-1]['content'])
        time.sleep(float(sys.argv[2]) if len(sys.argv) > 2 else 0.06)
        answer = json.dumps({'candidates': KNOWN.get(asked[1] if asked else '', []), 'sure': False}, ensure_ascii=False)
        out = json.dumps({'choices': [{'message': {'content': answer}}]}).encode()
        self.send_response(200)
        self.send_header('Content-Type', 'application/json')
        self.end_headers()
        self.wfile.write(out)


ThreadingHTTPServer(('127.0.0.1', int(sys.argv[1])), Handler).serve_forever()
