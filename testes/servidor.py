"""Site de teste para o simulador: página, foto e um vídeo falso entregue devagar, com retomada."""
import os, sys, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
PASTA = os.path.join(os.path.dirname(os.path.abspath(__file__)), "site")
TIPOS = {"png": "image/png", "m3u8": "application/vnd.apple.mpegurl", "ts": "video/mp2t", "m4s": "video/iso.segment", "mp4": "video/mp4"}
COMECO = time.time()
VIDEO = bytes(range(256)) * 4 * 1024 * 8  # 8 MB

class Site(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    def do_GET(self):
        nome = self.path.split("?")[0].lstrip("/")
        # Transmissão ao vivo: a janela anda conforme o relógio. "/leva" imita os sites que redirecionam e escondem o tipo
        if nome == "leva": self.send_response(302); self.send_header("Location", "/vivo/mestre"); self.send_header("Content-Length", "0"); self.end_headers(); return
        if nome == "vivo/mestre": return self.manda(b"#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=300000,RESOLUTION=320x180\nagora.m3u8\n", TIPOS["m3u8"], False)
        if nome == "vivo/fachada.m3u8": return self.manda(b"#EXTM3U\n#EXT-X-TARGETDURATION:2\n#EXTINF:2.0,\nmedia.mp4\n#EXTINF:2.0,\nmedia.mp4\n", TIPOS["m3u8"], False)
        if nome == "vivo/agora.m3u8":
            n = min(int(time.time() - COMECO) // 2, 590)
            return self.manda(("#EXTM3U\n#EXT-X-VERSION:3\n#EXT-X-TARGETDURATION:2\n#EXT-X-MEDIA-SEQUENCE:%d\n" % n + "".join("#EXTINF:2.0,\n/hls/vivo/v%d.ts\n" % i for i in range(n, n + 6))).encode(), TIPOS["m3u8"], False)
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
