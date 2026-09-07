from concurrent.futures import ThreadPoolExecutor

import pytest
from fastapi.testclient import TestClient

from shizzle_ingest.app import create_app
from shizzle_ingest.store import Store
from shizzle_ingest.urls import video_id

ID = "mvfFv6bc23o"
HEADERS = {"X-Shizzle-Client": "local-queue"}


@pytest.mark.parametrize(
    "url",
    [
        f"https://youtu.be/{ID}?si=tracking",
        f"https://www.youtube.com/watch?v={ID}&list=playlist&start=30",
        f"https://m.youtube.com/watch?v={ID}",
        f"https://music.youtube.com/watch?v={ID}",
        f"https://youtube.com/shorts/{ID}",
        f"https://youtube.com/live/{ID}",
    ],
)
def test_normalization(url):
    assert video_id(url) == ID


@pytest.mark.parametrize(
    "url",
    [
        "file:///tmp/secret",
        "http://127.0.0.1/admin",
        f"https://youtube.com.attacker.test/watch?v={ID}",
        f"https://youtube.com@attacker.test/watch?v={ID}",
        f"https://youtube.com:8443/watch?v={ID}",
        "https://youtube.com/playlist?list=123",
        "https://youtu.be/too-short",
        f"https://youtube.com/watch?v={ID}&v=BaW_jenozKc",
    ],
)
def test_invalid_sources(url):
    with pytest.raises(ValueError):
        video_id(url)


def test_duplicates_claims_and_restart(tmp_path):
    store = Store(tmp_path)
    with ThreadPoolExecutor(max_workers=8) as pool:
        results = list(pool.map(lambda _: store.add(ID), range(16)))
    assert len({row["id"] for row in results}) == 1
    with ThreadPoolExecutor(max_workers=4) as pool:
        claims = list(pool.map(lambda _: store.claim(), range(4)))
    assert sum(row is not None for row in claims) == 1
    restarted = Store(tmp_path)
    restarted.recover()
    assert restarted.claim()["id"] == results[0]["id"]
    restarted.update(
        results[0]["id"], state="downloaded", progress=100, metadata={"title": "Saved"}
    )
    restarted.recover()
    assert restarted.claim() is None
    assert Store(tmp_path).get(results[0]["id"])["state"] == "downloaded"


def test_api_queue_is_separate_from_processing_and_hides_source(tmp_path):
    app = create_app(tmp_path, run_worker=False)
    with TestClient(app, base_url="http://127.0.0.1:8766") as client:
        response = client.post(
            "/api/acquisitions",
            headers=HEADERS,
            json={"url": f"https://youtu.be/{ID}?secret=do-not-echo"},
        )
        assert response.status_code == 202
        assert response.json()["state"] == "queued"
        assert response.json()["archive_state"] == "not_uploaded"
        assert "do-not-echo" not in response.text
        identifier = response.json()["id"]
        duplicate = client.post(
            "/api/acquisitions",
            headers=HEADERS,
            json={"url": f"https://www.youtube.com/watch?v={ID}"},
        )
        assert duplicate.json()["id"] == identifier
        assert client.get(f"/api/acquisitions/{identifier}/source").status_code == 409
        assert (
            client.post(
                f"/api/acquisitions/{identifier}/process", headers=HEADERS, json={}
            ).status_code
            == 404
        )
        assert client.get("/health").json()["cloud_upload_enabled"] is False
        app.state.store.update(identifier, state="failed", error_code="DOWNLOAD_FAILED")
        assert (
            client.post(f"/api/acquisitions/{identifier}/retry", headers=HEADERS, json={}).json()[
                "state"
            ]
            == "queued"
        )


def test_local_request_boundary_and_errors(tmp_path):
    with TestClient(
        create_app(tmp_path, run_worker=False), base_url="http://127.0.0.1:8766"
    ) as client:
        data = {"url": f"https://youtu.be/{ID}"}
        assert client.post("/api/acquisitions", json=data).status_code == 403
        assert (
            client.post(
                "/api/acquisitions",
                headers={**HEADERS, "Origin": "https://attacker.test"},
                json=data,
            ).status_code
            == 403
        )
        assert (
            client.post(
                "/api/acquisitions", headers={**HEADERS, "Host": "attacker.test"}, json=data
            ).status_code
            == 400
        )
        response = client.post("/api/acquisitions", headers=HEADERS, json={"url": "secret" * 1000})
        assert response.status_code == 422
        assert "secret" not in response.text
        assert client.get("/").status_code == 200
        assert client.get("/static/app.js").status_code == 200


def test_source_route_only_serves_completed_local_file(tmp_path):
    app = create_app(tmp_path, run_worker=False)
    item = app.state.store.add(ID)
    directory = app.state.store.directory(item["id"])
    directory.mkdir(parents=True)
    (directory / "source.mp4").write_bytes(b"test fixture")
    app.state.store.update(item["id"], state="downloaded")
    with TestClient(app, base_url="http://127.0.0.1:8766") as client:
        assert client.get(f"/api/acquisitions/{item['id']}/source").content == b"test fixture"
        assert client.get("/api/acquisitions/not-a-uuid/source").status_code == 404
