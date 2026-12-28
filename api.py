"""La API de las máquinas de Tendalia (datos inventados). Corre solo dentro de tu taller.

Se maneja con api.sh: no hace falta correr este archivo a mano.
"""
import json
import os
import re
import socket
import sys
import threading
import time
from datetime import date, datetime
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from math import ceil
from pathlib import Path
from urllib.parse import parse_qs, urlsplit

AQUI = Path(__file__).resolve().parent
PUERTO = int(os.environ.get("API_PUERTO", 8000))
LENTA = float(os.environ.get("API_LENTA", 30))  # segundos que tarda con la falla «lenta»
LLAVE = os.environ.get("API_LLAVE", "")         # la pone api.sh

candado = threading.Lock()  # atiende varias peticiones a la vez: se cuenta de una en una
cuenta = {}                 # lo que lleva contado la falla puesta


def vacia(pagina=1, paginas=1, total=0):
    return {"pagina": pagina, "paginas": paginas, "total": total, "ciclos": []}


class API(BaseHTTPRequestHandler):
    def do_GET(self):
        # api.sh escribe la falla en un archivo: «nombre número marca». Se lee en cada petición.
        try:
            falla = (AQUI / "api.falla").read_text().split()
        except FileNotFoundError:
            falla = []
        nombre, limite_corte = (falla[0], int(falla[1])) if falla else ("", 0)

        with candado:
            if falla != cuenta.get("falla"):  # falla nueva: la cuenta empieza de cero
                cuenta.update(falla=falla, peticiones=0, paginas={}, recientes=[])
            cuenta["peticiones"] += 1
            turno = cuenta["peticiones"]

        if nombre == "corte" and turno > limite_corte:
            return  # ya se está apagando: esta se queda sin respuesta
        if nombre == "lenta":
            time.sleep(LENTA)
        self.responde(*self.decide(nombre))
        if nombre == "corte" and turno == limite_corte:
            (AQUI / "api.falla").unlink(missing_ok=True)  # al volver a encender, ya no está
            self.connection.shutdown(socket.SHUT_WR)  # que la última respuesta llegue completa
            os._exit(0)

    def decide(self, falla):
        """Devuelve el código y el cuerpo de la respuesta (y, a veces, encabezados)."""
        if falla == "error":
            return 500, vacia()  # parece un día sin lavadas: solo el código delata el error
        if (AQUI / "api.llave").exists() and self.headers.get("Authorization") != f"Bearer {LLAVE}":
            return 401, {"error": "Falta la llave o no es la correcta. Se esperaba el encabezado Authorization: Bearer <llave>."}
        if falla == "limite":
            with candado:
                ahora = time.monotonic()
                recientes = [t for t in cuenta["recientes"] if ahora - t < 10]
                cuenta["recientes"] = recientes
                if len(recientes) >= 5:
                    espera = ceil(recientes[0] + 10 - ahora)
                    return 429, {"error": f"Demasiadas peticiones: van 5 en 10 segundos. Espera {espera} segundos."}, {"Retry-After": espera}
                recientes.append(ahora)

        url = urlsplit(self.path)
        if url.path != "/lavadas":
            return 404, {"error": "Esa ruta no existe. Se esperaba /lavadas?dia=AAAA-MM-DD&pagina=1"}
        pedido = parse_qs(url.query)
        dia = pedido.get("dia", [""])[0]
        pagina = pedido.get("pagina", ["1"])[0]
        try:
            assert re.fullmatch(r"\d{4}-\d{2}-\d{2}", dia)
            date.fromisoformat(dia)  # rechaza fechas que no existen, como 2027-02-30
        except (AssertionError, ValueError):
            return 400, {"error": "Falta el día o está mal escrito. Se esperaba dia=AAAA-MM-DD, como dia=2027-02-15."}
        if not re.fullmatch(r"[1-9]\d{0,5}", pagina):
            return 400, {"error": "La página está mal escrita. Se esperaba un número desde 1, como pagina=2."}
        pagina = int(pagina)

        if falla == "caida":
            with candado:
                veces = cuenta["paginas"].get((dia, pagina), 0) + 1
                cuenta["paginas"][dia, pagina] = veces
            if veces <= 2:
                return 503, {"error": "El servicio no está disponible por ahora. Vuelve a intentar."}

        carpeta = AQUI / "maquinas" / f"publicado={dia}"
        archivo = carpeta / f"pagina-{pagina}.json"
        if archivo.is_file():
            return 200, archivo.read_bytes()
        if carpeta.is_dir():  # página después de la última
            primera = json.loads((carpeta / "pagina-1.json").read_bytes())
            return 200, vacia(pagina, primera["paginas"], primera["total"])
        return 200, vacia(pagina)  # día sin entrega

    def responde(self, codigo, cuerpo, encabezados={}):
        if not isinstance(cuerpo, bytes):
            cuerpo = json.dumps(cuerpo, ensure_ascii=False).encode()
        # el registro anota hora, petición y código; la llave nunca
        peticion = " ".join(self.requestline.split()[:2])
        if LLAVE:
            peticion = peticion.replace(LLAVE, "***")
        with candado, open(AQUI / "api.log", "a", encoding="utf-8") as registro:
            registro.write(f"{datetime.now():%Y-%m-%d %H:%M:%S} {peticion} {codigo}\n")
        self.send_response(codigo)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(cuerpo)))
        for nombre, valor in encabezados.items():
            self.send_header(nombre, str(valor))
        self.end_headers()
        self.wfile.write(cuerpo)

    def send_error(self, codigo, *_):  # peticiones que no son GET: también en JSON
        self.responde(codigo, {"error": "Petición no admitida. Se esperaba un GET."})

    def log_message(self, *_):  # el registro lo escribe responde()
        pass


class Servidor(ThreadingHTTPServer):
    allow_reuse_address = os.name != "nt"  # en Windows dejaría compartir un puerto ocupado


try:
    servidor = Servidor(("127.0.0.1", PUERTO), API)
except OSError:
    sys.exit(f"El puerto {PUERTO} ya está ocupado por otro programa. Ciérralo y vuelve a encender.")
print("lista", flush=True)  # api.sh espera este renglón
servidor.serve_forever()
