"""Die KI-Modelle: laden beim ersten Gebrauch, herunterladen falls nötig.

Alle Modelle haben freie Lizenzen (geprüft):
- Inhaltssuche: OpenCLIP XLM-RoBERTa-Base ViT-B/32 (LAION-5B), MIT. Versteht Deutsch und Englisch.
- Gesichter finden: YuNet (OpenCV Zoo), MIT.
- Gesichter erkennen: SFace (OpenCV Zoo), Apache 2.0.
- Text in Bildern: PP-OCR über RapidOCR, Apache 2.0.
"""

from __future__ import annotations

import logging
import os
import threading
import urllib.request
from pathlib import Path

import numpy as np
import onnxruntime as ort

log = logging.getLogger("pictscher.ki")

MODELL_ORDNER = Path(os.environ.get("PZ_KI_MODELLE", "/modelle"))
# Standard: ein Viertel der Kerne (mind. 1, max. 4). Die KI ist Hintergrundarbeit, das NAS soll kühl bleiben.
THREADS = int(os.environ.get("PZ_KI_THREADS", "0")) or max(1, min(4, (os.cpu_count() or 4) // 4))

HF = "https://huggingface.co"
CLIP_REPO = "immich-app/XLM-Roberta-Base-ViT-B-32__laion5b_s13b_b90k"
DATEIEN = {
    "clip/visual.onnx": f"{HF}/{CLIP_REPO}/resolve/main/visual/model.onnx",
    "clip/textual.onnx": f"{HF}/{CLIP_REPO}/resolve/main/textual/model.onnx",
    "clip/tokenizer.json": f"{HF}/{CLIP_REPO}/resolve/main/textual/tokenizer.json",
    "gesicht/yunet.onnx": f"{HF}/opencv/face_detection_yunet/resolve/main/face_detection_yunet_2023mar.onnx",
    "gesicht/sface.onnx": f"{HF}/opencv/face_recognition_sface/resolve/main/face_recognition_sface_2021dec.onnx",
}

CLIP_GROESSE = 224
CLIP_MITTEL = np.array([0.48145466, 0.4578275, 0.40821073], dtype=np.float32)
CLIP_STREUUNG = np.array([0.26862954, 0.26130258, 0.27577711], dtype=np.float32)
CLIP_TEXTLAENGE = 77

_sperre = threading.Lock()
_geladen: dict[str, object] = {}
zustand: dict[str, str | None] = {"laedt": None, "fehler": None}


def anbieter() -> list[str]:
    """GPU wenn vorhanden (KI-Helfer mit Nvidia), sonst CPU."""
    verfuegbar = ort.get_available_providers()
    bevorzugt = [p for p in ("CUDAExecutionProvider", "OpenVINOExecutionProvider") if p in verfuegbar]
    return bevorzugt + ["CPUExecutionProvider"]


def geraet() -> str:
    a = anbieter()[0]
    return {"CUDAExecutionProvider": "gpu", "OpenVINOExecutionProvider": "openvino"}.get(a, "cpu")


def datei(name: str) -> Path:
    """Gibt den Pfad einer Modelldatei zurück und lädt sie bei Bedarf herunter."""
    ziel = MODELL_ORDNER / name
    if ziel.exists():
        return ziel
    ziel.parent.mkdir(parents=True, exist_ok=True)
    teil = ziel.with_suffix(ziel.suffix + ".teil")
    log.info("Lade %s herunter …", name)
    zustand["laedt"] = name
    try:
        with urllib.request.urlopen(DATEIEN[name], timeout=60) as antwort, open(teil, "wb") as aus:
            while block := antwort.read(1 << 20):
                aus.write(block)
        teil.replace(ziel)
    finally:
        zustand["laedt"] = None
    return ziel


def _sitzung(pfad: Path) -> ort.InferenceSession:
    opt = ort.SessionOptions()
    opt.intra_op_num_threads = THREADS
    opt.inter_op_num_threads = 1
    return ort.InferenceSession(str(pfad), sess_options=opt, providers=anbieter())


def _einmal(name: str, laden):
    if name in _geladen:
        return _geladen[name]
    with _sperre:
        if name not in _geladen:
            try:
                _geladen[name] = laden()
                zustand["fehler"] = None
            except Exception as fehler:
                zustand["fehler"] = f"{name}: {fehler}"
                raise
    return _geladen[name]


def clip_bild() -> ort.InferenceSession:
    return _einmal("clip_bild", lambda: _sitzung(datei("clip/visual.onnx")))


def clip_text():
    def laden():
        from tokenizers import Tokenizer

        tok = Tokenizer.from_file(str(datei("clip/tokenizer.json")))
        return tok, _sitzung(datei("clip/textual.onnx"))

    return _einmal("clip_text", laden)


def gesichter():
    def laden():
        import cv2

        cv2.setNumThreads(THREADS)

        # Eingabe immer 1280 × 1280 (siehe analyse.DETEKTION)
        finder = cv2.FaceDetectorYN.create(str(datei("gesicht/yunet.onnx")), "", (1280, 1280), 0.75, 0.3, 50)
        erkenner = cv2.FaceRecognizerSF.create(str(datei("gesicht/sface.onnx")), "")
        return finder, erkenner

    return _einmal("gesichter", laden)


def ocr():
    def laden():
        from rapidocr_onnxruntime import RapidOCR

        return RapidOCR()

    return _einmal("ocr", laden)


def geladene() -> list[str]:
    return sorted(_geladen)
