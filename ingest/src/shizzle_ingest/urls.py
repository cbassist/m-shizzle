import re
from urllib.parse import parse_qs, urlsplit

VIDEO_ID = re.compile(r"[A-Za-z0-9_-]{11}\Z")
HOSTS = {"youtube.com", "www.youtube.com", "m.youtube.com", "music.youtube.com"}


def video_id(value: str) -> str:
    """Accept one explicit YouTube video; discard playlist/tracking/query credentials."""
    try:
        url = urlsplit(value.strip())
        if url.scheme not in {"https", "http"} or url.username or url.password or url.port:
            raise ValueError
        if url.hostname in {"youtu.be", "www.youtu.be"}:
            candidate = url.path.removeprefix("/")
        elif url.hostname in HOSTS and url.path == "/watch":
            values = parse_qs(url.query).get("v", [])
            if len(values) != 1:
                raise ValueError
            candidate = values[0]
        elif url.hostname in HOSTS:
            parts = url.path.split("/")
            if len(parts) != 3 or parts[1] not in {"shorts", "live", "embed"}:
                raise ValueError
            candidate = parts[2]
        else:
            raise ValueError
        if not VIDEO_ID.fullmatch(candidate):
            raise ValueError
        return candidate
    except ValueError:
        raise ValueError("Paste a link to one YouTube video.") from None


def canonical_url(identifier: str) -> str:
    if not VIDEO_ID.fullmatch(identifier):
        raise ValueError("Invalid video ID")
    return f"https://www.youtube.com/watch?v={identifier}"
