"""Die eigentliche Arbeit: ein Bild rein, Vektoren, Gesichter und Text raus."""

from __future__ import annotations

import io
import threading

import numpy as np
from PIL import Image

from . import modelle

# Gesichter kleiner als das (in Pixeln, im auf 1600 px verkleinerten Bild) sind zu unscharf zum Erkennen.
MIN_GESICHT = 32
MAX_SEITE = 1600
# Gesichtssuche auf einem Quadrat dieser Grösse (längere Bildseite wird darauf verkleinert)
DETEKTION = 1280

# OpenCV-Netze und RapidOCR sind nicht threadsicher: immer nur ein Bild gleichzeitig
_gesicht_sperre = threading.Lock()
_text_sperre = threading.Lock()


# Gegen «Bildbomben»: Pictscher schickt Vorschaubilder (höchstens 2048 px); alles über 100 Megapixel ist verdächtig.
Image.MAX_IMAGE_PIXELS = 100_000_000
# Nur die Formate, die Pictscher schickt; exotische Decoder bleiben aus
FORMATE = ["WEBP", "JPEG", "PNG"]


def bild_laden(daten: bytes) -> Image.Image:
    bild = Image.open(io.BytesIO(daten), formats=FORMATE)
    if bild.width * bild.height > Image.MAX_IMAGE_PIXELS:
        raise ValueError("Bild zu gross")
    bild.draft("RGB", (MAX_SEITE, MAX_SEITE))
    bild = bild.convert("RGB")
    if max(bild.size) > MAX_SEITE:
        bild.thumbnail((MAX_SEITE, MAX_SEITE), Image.Resampling.LANCZOS)
    return bild


def _normal(v: np.ndarray) -> list[float]:
    v = v.astype(np.float32).reshape(-1)
    n = float(np.linalg.norm(v)) or 1.0
    return [round(float(x), 6) for x in v / n]


def clip_bild(bild: Image.Image) -> list[float]:
    """Bildvektor für die Inhaltssuche: kürzere Seite auf 224, Mitte ausschneiden, normieren."""
    g = modelle.CLIP_GROESSE
    b, h = bild.size
    f = g / min(b, h)
    klein = bild.resize((max(g, round(b * f)), max(g, round(h * f))), Image.Resampling.BICUBIC)
    l, o = (klein.width - g) // 2, (klein.height - g) // 2
    klein = klein.crop((l, o, l + g, o + g))
    x = (np.asarray(klein, dtype=np.float32) / 255.0 - modelle.CLIP_MITTEL) / modelle.CLIP_STREUUNG
    x = x.transpose(2, 0, 1)[None]
    sitzung = modelle.clip_bild()
    aus = sitzung.run(None, {sitzung.get_inputs()[0].name: x})[0]
    return _normal(aus)


def clip_text(text: str) -> list[float]:
    """Textvektor für die Suche, im selben Raum wie die Bildvektoren."""
    tok, sitzung = modelle.clip_text()
    kodiert = tok.encode(text.strip()[:300])
    ids = kodiert.ids[: modelle.CLIP_TEXTLAENGE]
    if len(ids) == modelle.CLIP_TEXTLAENGE:
        ids[-1] = 2  # </s> am Ende behalten
    pad = tok.token_to_id("<pad>")
    pad = 1 if pad is None else pad
    maske = [1] * len(ids) + [0] * (modelle.CLIP_TEXTLAENGE - len(ids))
    ids = ids + [pad] * (modelle.CLIP_TEXTLAENGE - len(ids))
    eingaben = {}
    for e in sitzung.get_inputs():
        if "mask" in e.name:
            eingaben[e.name] = np.array([maske], dtype=np.int32 if "int32" in e.type else np.int64)
        else:
            eingaben[e.name] = np.array([ids], dtype=np.int32 if "int32" in e.type else np.int64)
    aus = sitzung.run(None, eingaben)[0]
    return _normal(aus)


def gesichter(bild: Image.Image) -> list[dict]:
    with _gesicht_sperre:
        return _gesichter(bild)


def _gesichter(bild: Image.Image) -> list[dict]:
    """Findet Gesichter und berechnet für jedes einen Vektor. Box relativ zur Bildgrösse (0..1)."""
    import cv2

    finder, erkenner = modelle.gesichter()
    # Feste Eingabegrösse: Bild verkleinern und auf ein Quadrat legen. OpenCV 5 erlaubt keinen
    # Grössenwechsel zwischen Bildern, und so rechnet jedes Bild gleich schnell.
    rgb = np.asarray(bild)
    h0, b0 = rgb.shape[:2]
    f = min(1.0, DETEKTION / max(h0, b0))
    if f < 1.0:
        rgb = cv2.resize(rgb, (round(b0 * f), round(h0 * f)), interpolation=cv2.INTER_AREA)
    h, b = rgb.shape[:2]
    bgr = np.zeros((DETEKTION, DETEKTION, 3), dtype=np.uint8)
    bgr[:h, :b] = cv2.cvtColor(rgb, cv2.COLOR_RGB2BGR)
    _, funde = finder.detect(bgr)
    ergebnis = []
    if funde is None:
        return ergebnis
    for f in funde:
        x, y, w, hh, score = float(f[0]), float(f[1]), float(f[2]), float(f[3]), float(f[14])
        if min(w, hh) < MIN_GESICHT:
            continue
        ausschnitt = erkenner.alignCrop(bgr, f)
        vektor = erkenner.feature(ausschnitt)
        x0, y0 = max(0.0, x), max(0.0, y)
        ergebnis.append({
            "box": [round(x0 / b, 5), round(y0 / h, 5), round(min(w, b - x0) / b, 5), round(min(hh, h - y0) / h, 5)],
            "score": round(score, 4),
            "vektor": _normal(vektor),
        })
    return ergebnis


def text(bild: Image.Image) -> str:
    """Text im Bild (Schilder, Dokumente, Screenshots), für die Suche."""
    engine = modelle.ocr()
    with _text_sperre:
        ergebnis, _ = engine(np.asarray(bild))
    if not ergebnis:
        return ""
    teile = [t for _, t, s in ergebnis if float(s) >= 0.7 and len(t.strip()) >= 2]
    return " ".join(teile)[:5000]
