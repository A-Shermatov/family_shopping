from fastapi import Request

from app.core.config import get_settings


def client_ip(request: Request) -> str | None:
    """Client IP, honouring X-Forwarded-For set by the nginx reverse proxy."""
    if get_settings().trust_proxy_headers:
        forwarded = request.headers.get("x-forwarded-for")
        if forwarded:
            return forwarded.split(",")[0].strip()[:45]
        real_ip = request.headers.get("x-real-ip")
        if real_ip:
            return real_ip.strip()[:45]
    return request.client.host if request.client else None
