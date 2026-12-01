"""Shared IP rate limiter for public endpoints.

It lives outside main.py so endpoint modules can import it without a circular
import. Counters are kept in each process's memory, so they are a first line
of defence only. Workflow runs also have daily limits stored in the database.
"""

import ipaddress

from fastapi import Request
from slowapi import Limiter

from app.core.config import get_settings


def get_client_ip(request: Request) -> str:
    """Return the visitor's IP address.

    By default this is the address that connected to the server. On a host with
    a proxy, that can be the proxy, so every visitor would share one limit.
    CLIENT_IP_HEADER names a header to use instead. Only set it if the host
    always replaces that header, or visitors could fake their address.

    The header must contain exactly one valid address. Anything else is ignored.
    """
    header = get_settings().CLIENT_IP_HEADER
    if header:
        values = request.headers.getlist(header)
        if len(values) == 1:
            try:
                return str(ipaddress.ip_address(values[0].strip()))
            except ValueError:
                pass
    return request.client.host if request.client else "unknown"


def rate_limit_key(request: Request) -> str:
    """Group IPv6 addresses by /64, since one visitor usually controls a whole /64."""
    ip = get_client_ip(request)
    try:
        address = ipaddress.ip_address(ip)
    except ValueError:
        return ip
    if address.version == 6:
        return str(ipaddress.ip_network((address, 64), strict=False))
    return ip


limiter = Limiter(key_func=rate_limit_key)
