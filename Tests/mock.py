from http.server import *
class H(BaseHTTPRequestHandler):
    def do_GET(s):
        ok=s.path.startswith("/ok"); b=b'{"ac":[{"hex":"4005c1","lat":1,"lon":2}]}' if ok else b'{}'
        s.send_response(200 if ok else 500 if s.path.startswith("/bad") else 404); s.send_header("Content-Length",str(len(b))); s.end_headers(); s.wfile.write(b)
    def log_message(s,*a): pass
ThreadingHTTPServer(("127.0.0.1",18473),H).serve_forever()
