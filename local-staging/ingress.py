"""Loopback ingress. No app code, DB network, credentials or dynamic upstream."""
import socket
import socketserver
import select

class Forward(socketserver.BaseRequestHandler):
    def handle(self):
        with socket.socket(socket.AF_UNIX) as upstream:
            upstream.connect("/run/nikcar/app.sock")
            peer={upstream:self.request,self.request:upstream}
            while True:
                ready,_,_=select.select(list(peer),[],[],30)
                if not ready: return
                for stream in ready:
                    data=stream.recv(65536)
                    if not data: return
                    peer[stream].sendall(data)

class Server(socketserver.ThreadingTCPServer):
    allow_reuse_address=True
    daemon_threads=True

Server(("0.0.0.0",8000),Forward).serve_forever()
