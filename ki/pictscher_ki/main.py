"""Pictscher-KI: ein kleiner HTTP-Dienst, den der Pictscher-Server mit Bildern füttert.

Läuft neben dem Server im NAS (CPU) oder als KI-Helfer auf einem stärkeren PC (GPU).
Er speichert nichts ausser den Modelldateien; alle Ergebnisse gehen an den Server zurück.
"""

from __future__ import annotations

import hmac
import logging
import os
import time

# Die KI ist Hintergrundarbeit: niedrige Priorität, damit das NAS und andere Container flüssig bleiben
if hasattr(os, "nice"):
    try:
        os.nice(10)
    except OSError:
        pass

from fastapi import FastAPI, HTTPException, Query, Request
from pydantic import BaseModel

from . import analyse, modelle

VERSION = "0.2.0"
SCHLUESSEL = os.environ.get("PZ_KI_SCHLUESSEL", "")
OCR_AN = os.environ.get("PZ_KI_OCR", "an") != "aus"
# Pictscher schickt Vorschaubilder von wenigen MB; grössere Anfragen sind Missbrauch
MAX_BILD_BYTES = 32 * 1024 * 1024

logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")
app = FastAPI(title="Pictscher-KI", version=VERSION, docs_url=None, redoc_url=None)


def _pruefen(req: Request) -> None:
    """Mit PZ_KI_SCHLUESSEL antwortet der Dienst nur, wer den Schlüssel kennt (für KI-Helfer im Netz)."""
    if SCHLUESSEL and not hmac.compare_digest(req.headers.get("x-pictscher-schluessel", ""), SCHLUESSEL):
        raise HTTPException(401, "Falscher oder fehlender Schlüssel.")


@app.get("/status")
def status(req: Request):
    _pruefen(req)
    return {
        "dienst": "pictscher-ki",
        "version": VERSION,
        "geraet": modelle.geraet(),
        "geladen": modelle.geladene(),
        "laedt": modelle.zustand["laedt"],
        "fehler": modelle.zustand["fehler"],
        "ocr": OCR_AN,
    }


@app.post("/analyse")
async def bild_analysieren(req: Request, was: str = Query("clip,gesichter,text")):
    """Rohdaten des Bildes im Body (JPEG/WebP/PNG). Antwort: nur, was angefragt wurde."""
    _pruefen(req)
    # Grösse begrenzen, bevor alles im Speicher liegt
    if int(req.headers.get("content-length") or 0) > MAX_BILD_BYTES:
        raise HTTPException(413, "Bild zu gross.")
    puffer = bytearray()
    async for stueck in req.stream():
        puffer.extend(stueck)
        if len(puffer) > MAX_BILD_BYTES:
            raise HTTPException(413, "Bild zu gross.")
    daten = bytes(puffer)
    if not daten:
        raise HTTPException(400, "Kein Bild erhalten.")
    try:
        bild = analyse.bild_laden(daten)
    except Exception:
        raise HTTPException(422, "Bild lässt sich nicht lesen.")
    teile = set(was.split(","))
    start = time.perf_counter()
    antwort: dict = {}
    # Die Modelle rechnen im Thread-Pool, damit der Dienst ansprechbar bleibt
    from starlette.concurrency import run_in_threadpool

    if "clip" in teile:
        antwort["clip"] = await run_in_threadpool(analyse.clip_bild, bild)
    if "gesichter" in teile:
        antwort["gesichter"] = await run_in_threadpool(analyse.gesichter, bild)
    if "text" in teile:
        antwort["text"] = await run_in_threadpool(analyse.text, bild) if OCR_AN else ""
    antwort["ms"] = round((time.perf_counter() - start) * 1000)
    return antwort


class TextAnfrage(BaseModel):
    texte: list[str]


@app.post("/text")
async def text_vektoren(req: Request, anfrage: TextAnfrage):
    """Suchbegriffe in Vektoren umwandeln (im selben Raum wie die Bilder)."""
    _pruefen(req)
    if not anfrage.texte or len(anfrage.texte) > 64 or any(len(t) > 1000 for t in anfrage.texte):
        raise HTTPException(400, "1 bis 64 Texte mit je höchstens 1000 Zeichen.")
    from starlette.concurrency import run_in_threadpool

    return {"clip": [await run_in_threadpool(analyse.clip_text, t) for t in anfrage.texte]}


def starten() -> None:
    import uvicorn

    if not SCHLUESSEL:
        logging.warning(
            "PZ_KI_SCHLUESSEL ist leer: Jeder im Netz kann diesen KI-Dienst benutzen. "
            "Bitte einen langen Schlüssel setzen, denselben auch im Pictscher-Container."
        )
    uvicorn.run(app, host=os.environ.get("PZ_KI_HOST", "0.0.0.0"), port=int(os.environ.get("PZ_KI_PORT", "3003")), log_level="warning")


if __name__ == "__main__":
    starten()
