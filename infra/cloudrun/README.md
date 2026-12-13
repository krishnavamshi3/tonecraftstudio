# Cloud Run ffmpeg render image

The final-export **video assembly** (normalize each segment → slice the matching
audio window → concat → mux, optionally burning karaoke subtitles) runs ffmpeg,
which Cloud **Functions** can't do in-process within their timeout/runtime limits
(ADR‑0002). So assembly runs here: a tiny HTTP service wrapping the existing
`FfmpegMediaAssembler`.

```
Flutter ──▶ Function (assemble_video)
                │  JobCoordinator writes jobs/{jobId}=generating   (ARCHITECTURE §6)
                │  AssembleVideoUseCase does the pure planning
                ▼
          RemoteMediaAssembler  ──POST /assemble (AssemblySpec wire JSON)──▶  THIS SERVICE
                                 ◀─────────── rendered MP4 (raw body) ───────
                │  store MP4, jobs/{jobId}=ready
                ▼
```

The Function selects `RemoteMediaAssembler` over the in-process `FfmpegMediaAssembler`
whenever **`ASSEMBLY_SERVICE_URL`** is set (see `functions/tonecraft/container.py`).
The wire contract (`spec_to_payload` / `payload_to_spec`, media bytes inline as
base64) is defined once in
`functions/tonecraft/infrastructure/media/assembly_wire.py` and imported by both
sides.

## Endpoints

| Method | Path        | Body                      | Response                     |
|--------|-------------|---------------------------|------------------------------|
| GET    | `/healthz`  | —                         | `200 ok`                     |
| POST   | `/assemble` | assembly wire JSON (v1)   | `200` MP4 (`video/mp4`) · `400` bad spec · `500` render failure |

## Files

- `Dockerfile` — `python:3.12-slim` + ffmpeg, copies the pure `tonecraft` media
  package + `server.py`, serves via gunicorn.
- `server.py` — Flask app (`/healthz`, `/assemble`).
- `requirements.txt` — `flask`, `gunicorn` only (the render path is otherwise
  stdlib; no firebase/google-genai).
- `smoke_render.py` — standalone local smoke test (builds a sample payload, POSTs,
  saves the MP4).

## Build & run locally (the Phase‑E done‑check)

Build context is the **repo root** (the image copies `functions/tonecraft`); a
repo-root `.dockerignore` ships only that package + this directory.

```bash
# from the repo root
docker build -f infra/cloudrun/Dockerfile -t tonecraft-render:local .
docker run --rm -p 8080:8080 tonecraft-render:local
```

Health check:

```bash
curl -fsS http://localhost:8080/healthz   # -> ok
```

Render a sample export (needs ffmpeg on the host just to synthesize the inputs):

```bash
# two short test clips + a sine audio track
ffmpeg -y -f lavfi -i testsrc=size=640x360:rate=24:duration=8 -pix_fmt yuv420p /tmp/clip_a.mp4
ffmpeg -y -f lavfi -i testsrc2=size=640x360:rate=24:duration=6 -pix_fmt yuv420p /tmp/clip_b.mp4
ffmpeg -y -f lavfi -i sine=frequency=440:duration=14 -c:a aac /tmp/song.m4a

python3 infra/cloudrun/smoke_render.py \
  --url http://localhost:8080 \
  --audio /tmp/song.m4a \
  --clip /tmp/clip_a.mp4:8 --clip /tmp/clip_b.mp4:6 \
  --out /tmp/master.mp4

ffprobe /tmp/master.mp4    # -> ~14s, 1280x720, h264 + aac
```

## Deploy to dev (scripted)

`gcloud auth login`, then `infra/cloudrun/deploy_dev.sh` (refuses non-`*-dev` projects): enables APIs, builds via
Cloud Build (`cloudbuild.yaml`), deploys the **private** service, grants the `assemble_video` Function's service
account `roles/run.invoker`, and writes `ASSEMBLY_SERVICE_URL` to the gitignored `functions/.env.dev`. Then
`firebase deploy --only functions --project tonecraft-vklabs-dev`. The Functions authenticate with an OIDC
identity token (`infrastructure/media/oidc.py`).

## Deploy manually (requires GCP credentials — not run in this repo's CI)

CI does **not** run ffmpeg or deploy this image (no GCP creds in CI; assembly is
covered in unit tests by `FakeMediaAssembler`). To deploy:

```bash
PROJECT=<your-gcp-project>
REGION=us-central1

gcloud builds submit --tag "gcr.io/$PROJECT/tonecraft-render" \
  --config - <<'YAML'
steps:
  - name: gcr.io/cloud-builders/docker
    args: ['build','-f','infra/cloudrun/Dockerfile','-t','gcr.io/$PROJECT_ID/tonecraft-render','.']
images: ['gcr.io/$PROJECT_ID/tonecraft-render']
YAML

gcloud run deploy tonecraft-render \
  --image "gcr.io/$PROJECT/tonecraft-render" \
  --region "$REGION" \
  --no-allow-unauthenticated \
  --memory 2Gi --cpu 2 --timeout 3600 --concurrency 1

# then point the Functions at it (keep the service private):
firebase functions:secrets:set ASSEMBLY_SERVICE_URL   # or set as an env var
```

Keep the service **private** (`--no-allow-unauthenticated`) and give the
Function's service account `roles/run.invoker`. `RemoteMediaAssembler` accepts a
`token_provider` that mints the OIDC identity token (audience = the service URL)
for the `Authorization: Bearer` header; wire it in `container.py` when deploying.
