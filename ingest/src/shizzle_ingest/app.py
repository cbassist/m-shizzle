import asyncio
import json
import os
import re
import signal
import sys
from contextlib import asynccontextmanager, suppress
from pathlib import Path

from fastapi import FastAPI, HTTPException, Request
from fastapi.exceptions import RequestValidationError
from fastapi.middleware.cors import CORSMiddleware
from fastapi.middleware.trustedhost import TrustedHostMiddleware
from fastapi.responses import FileResponse, JSONResponse
from fastapi.staticfiles import StaticFiles
from pydantic import BaseModel, Field

from .store import Store
from .urls import video_id

ORIGINS = {"http://127.0.0.1:8766", "http://localhost:8766"}
ERROR_CODES = {
    "DOWNLOAD_FAILED",
    "YOUTUBE_SIGN_IN_REQUIRED",
    "VIDEO_UNAVAILABLE",
    "SOURCE_SIZE",
    "LIVE_VIDEO",
    "SOURCE_INVALID",
}


class Submission(BaseModel):
    url: str = Field(max_length=2048)


async def perform(store, job):
    process = await asyncio.create_subprocess_exec(
        sys.executable,
        "-m",
        "shizzle_ingest.download",
        job["video_id"],
        str(store.directory(job["id"])),
        stdout=asyncio.subprocess.PIPE,
        stderr=asyncio.subprocess.DEVNULL,
        start_new_session=True,
    )
    completed = None
    error = "DOWNLOAD_FAILED"
    try:
        async with asyncio.timeout(3600):
            async for raw in process.stdout:
                try:
                    event = json.loads(raw)
                    if event.get("event") == "progress":
                        store.update(job["id"], progress=max(0, min(95, float(event["progress"]))))
                    elif event.get("event") == "complete":
                        completed = event["metadata"]
                    elif event.get("event") == "error" and event.get("error_code") in ERROR_CODES:
                        error = event["error_code"]
                except (ValueError, KeyError, TypeError):
                    continue
            code = await process.wait()
        if code == 0 and completed:
            store.update(job["id"], state="downloaded", progress=100, metadata=completed)
        else:
            store.update(job["id"], state="failed", error_code=error)
    finally:
        if process.returncode is None:
            with suppress(ProcessLookupError):
                os.killpg(process.pid, signal.SIGTERM)
            try:
                await asyncio.wait_for(process.wait(), 5)
            except TimeoutError:
                with suppress(ProcessLookupError):
                    os.killpg(process.pid, signal.SIGKILL)
                await process.wait()


async def worker(store):
    while True:
        job = store.claim()
        if job:
            try:
                await perform(store, job)
            except asyncio.CancelledError:
                raise
            except Exception:
                store.update(job["id"], state="failed", error_code="DOWNLOAD_FAILED")
        else:
            await asyncio.sleep(1)


def create_app(root=None, *, run_worker=True):
    store = Store(Path(root or os.environ.get("SHIZZLE_INGEST_DATA", "/data")))

    @asynccontextmanager
    async def lifespan(_app):
        task = None
        if run_worker:
            store.recover()
            task = asyncio.create_task(worker(store))
        yield
        if task:
            task.cancel()
            with suppress(asyncio.CancelledError):
                await task

    app = FastAPI(lifespan=lifespan, docs_url=None, redoc_url=None, openapi_url=None)
    app.state.store = store
    app.add_middleware(TrustedHostMiddleware, allowed_hosts=["localhost", "127.0.0.1"])
    app.add_middleware(
        CORSMiddleware,
        allow_origins=list(ORIGINS),
        allow_methods=["GET", "POST"],
        allow_headers=["Content-Type", "X-Shizzle-Client"],
    )

    @app.middleware("http")
    async def local_requests(request: Request, call_next):
        origin = request.headers.get("origin")
        if origin and origin not in ORIGINS:
            return JSONResponse({"detail": "Use the local Shizzle queue."}, status_code=403)
        if request.method == "POST":
            if (
                request.headers.get("x-shizzle-client") != "local-queue"
                or request.headers.get("content-type", "").split(";")[0] != "application/json"
            ):
                return JSONResponse({"detail": "Use the local Shizzle queue."}, status_code=403)
        response = await call_next(request)
        response.headers["Content-Security-Policy"] = (
            "default-src 'self'; script-src 'self'; style-src 'self'; img-src 'self'; media-src 'self'; frame-ancestors 'none'; base-uri 'none'"
        )
        response.headers["X-Content-Type-Options"] = "nosniff"
        response.headers["Cache-Control"] = "no-store"
        return response

    @app.exception_handler(RequestValidationError)
    async def invalid_request(_request, _exc):
        # Do not echo raw submitted URLs (E2), including in validation failures.
        return JSONResponse({"detail": "Paste a link to one YouTube video."}, status_code=422)

    @app.get("/health")
    def health():
        return {"status": "ok", "mode": "local_acquisition", "cloud_upload_enabled": False}

    @app.get("/api/acquisitions")
    def acquisitions():
        return {"acquisitions": store.list()}

    @app.post("/api/acquisitions", status_code=202)
    def submit(body: Submission):
        try:
            identifier = video_id(body.url)
        except ValueError as exc:
            raise HTTPException(422, str(exc)) from None
        return store.add(identifier)

    def require_job(identifier):
        if not re.fullmatch(r"[0-9a-f-]{36}", identifier) or not (job := store.get(identifier)):
            raise HTTPException(404, "Download not found.")
        return job

    @app.post("/api/acquisitions/{identifier}/retry")
    def retry(identifier: str):
        require_job(identifier)
        return store.retry(identifier)

    @app.get("/api/acquisitions/{identifier}/source")
    def source(identifier: str):
        job = require_job(identifier)
        path = store.directory(identifier) / "source.mp4"
        if job["state"] != "downloaded" or not path.is_file():
            raise HTTPException(409, "Source is not downloaded yet.")
        return FileResponse(path, media_type="video/mp4", filename=f"{job['video_id']}.mp4")

    static = Path(__file__).parent / "static"
    app.mount("/static", StaticFiles(directory=static), name="static")

    @app.get("/")
    def index():
        return FileResponse(static / "index.html")

    return app
