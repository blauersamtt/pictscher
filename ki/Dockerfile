# Pictscher-KI. Standard: CPU (amd64 und arm64). Mit --build-arg GERAET=gpu: Nvidia-GPU (amd64) für den KI-Helfer.
ARG GERAET=cpu

FROM python:3.12-slim AS basis-cpu
ENV ORT_PAKET=onnxruntime

FROM nvidia/cuda:12.8.1-cudnn-runtime-ubuntu24.04 AS basis-gpu
RUN apt-get update && apt-get install -y --no-install-recommends python3 python3-venv && rm -rf /var/lib/apt/lists/* \
 && python3 -m venv /venv
ENV PATH=/venv/bin:$PATH ORT_PAKET=onnxruntime-gpu

FROM basis-${GERAET}
WORKDIR /app
COPY requirements.txt .
# RapidOCR zieht sonst das grosse OpenCV mit Bildschirm-Bibliotheken; wir nehmen das Headless-OpenCV.
RUN grep -v -e rapidocr -e '^onnxruntime' requirements.txt > basis.txt \
 && pip install --no-cache-dir -r basis.txt "$ORT_PAKET>=1.22,<2" pyclipper shapely six PyYAML \
 && pip install --no-cache-dir --no-deps "rapidocr-onnxruntime>=1.2.3,<1.3"
COPY pictscher_ki pictscher_ki
ENV PZ_KI_MODELLE=/modelle PYTHONUNBUFFERED=1
VOLUME /modelle
EXPOSE 3003
USER 99:100
HEALTHCHECK --interval=30s --timeout=5s CMD python -c "import urllib.request;urllib.request.urlopen('http://localhost:3003/status')" || exit 1
CMD ["python", "-m", "pictscher_ki.main"]

# Logo in der Docker-Übersicht von Unraid, auch ohne Vorlage
LABEL org.opencontainers.image.title="Pictscher KI" \
      org.opencontainers.image.source="https://github.com/blauersamtt/pictscher" \
      net.unraid.docker.icon="https://raw.githubusercontent.com/blauersamtt/pictscher/main/brand/assets/app-icon/pictscher-256.png"
