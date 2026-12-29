"""Site de teste para o simulador: página, foto e um vídeo falso entregue devagar, com retomada."""
import os, sys, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
PASTA = os.path.join(os.path.dirname(os.path.abspath(__file__)), "site")
TIPOS = {"png": "image/png", "m3u8": "application/vnd.apple.mpegurl", "ts": "video/mp2t", "m4s": "video/iso.segment", "mp4": "video/mp4"}
VIDEO = bytes(range(256)) * 4 * 1024 * 8  # 8 MB

class Site(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    def do_GET(self):
        nome = self.path.split("?")[0].lstrip("/")
        if nome == "filme.mp4": return self.manda(VIDEO, "video/mp4", True)
        try: dados = open(os.path.join(PASTA, *[x for x in nome.split("/") if x != ".."]), "rb").read()
        except (OSError, IndexError): return self.manda(b"nada", "text/plain", False, 404)
        self.manda(dados, TIPOS.get(nome.rsplit(".", 1)[-1], "text/html; charset=utf-8"), False)
    def manda(self, dados, tipo, devagar, codigo=200):
        ini, fim, faixa = 0, len(dados) - 1, self.headers.get("Range")
        if faixa and codigo == 200:
            a, _, b = faixa.split("=")[1].partition("-"); ini = int(a or 0); fim = min(int(b), fim) if b else fim; codigo = 206
        print("PEDIDO", self.path, faixa, "origem:", self.headers.get("Referer"), flush=True)
        self.send_response(codigo)
        for k, v in {"Content-Type": tipo, "Content-Length": fim - ini + 1, "Accept-Ranges": "bytes", "ETag": '"v1"'}.items(): self.send_header(k, str(v))
        if codigo == 206: self.send_header("Content-Range", f"bytes {ini}-{fim}/{len(dados)}")
        self.end_headers()
        try:
            for i in range(ini, fim + 1, 262144):
                self.wfile.write(dados[i:min(i + 262144, fim + 1)])
                if devagar: time.sleep(0.2)
        except OSError: self.close_connection = True
    def log_message(self, *a): pass

ThreadingHTTPServer(("127.0.0.1", int(sys.argv[1])), Site).serve_forever()
