# Cloud Run ffmpeg render image (ADR-0002).
#
# Cloud Functions can't run long ffmpeg jobs in-process, so the final-export
# assembly runs here: a tiny HTTP service that reconstructs an AssemblySpec from
# the POSTed wire JSON and runs FfmpegMediaAssembler. A Firebase Function selects
# RemoteMediaAssembler (ASSEMBLY_SERVICE_URL) and POSTs to /assemble.
#
# Build context is the REPO ROOT (see infra/cloudrun/README.md) so the image can
# copy the pure media-assembly package out of functions/.
FROM python:3.12-slim

# ffmpeg + ffprobe are the whole reason this image exists.
RUN apt-get update \
    && apt-get install -y --no-install-recommends ffmpeg \
    && rm -rf /var/lib/apt/lists/*

ENV PYTHONUNBUFFERED=1 \
    PYTHONDONTWRITEBYTECODE=1 \
    PORT=8080

WORKDIR /app

COPY infra/cloudrun/requirements.txt ./requirements.txt
RUN pip install --no-cache-dir -r requirements.txt

# Only the pure tonecraft package (domain + infrastructure/media) is needed: the
# assembly path imports no firebase / google-genai, so the image stays slim and
# the AI SDKs never reach the renderer.
COPY functions/tonecraft ./tonecraft
COPY infra/cloudrun/server.py ./server.py

# Run unprivileged.
RUN useradd --create-home --uid 10001 renderer \
    && chown -R renderer:renderer /app
USER renderer

EXPOSE 8080

# A single render ties up a worker for its duration, so keep one worker with
# threads and no request timeout; Cloud Run scales instances for concurrency.
CMD exec gunicorn --bind "0.0.0.0:${PORT}" --workers 1 --threads 8 --timeout 0 server:app
