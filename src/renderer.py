# SPDX-License-Identifier: GPL-3.0-or-later
"""Manual AVTransport control. No discovery, redirects or public relay."""
from http.client import HTTPConnection
from urllib.parse import urlsplit
from xml.sax.saxutils import escape
import ipaddress

SERVICE = "urn:schemas-upnp-org:service:AVTransport:1"


def target(address, local=False):
    if any(ord(c) < 33 for c in address) or len(address) > 1024:
        raise ValueError
    url = urlsplit(address)
    if (
        url.scheme != "http"
        or url.username is not None
        or url.fragment
        or url.query
        or not url.path.startswith("/")
        or url.port == 0
    ):
        raise ValueError
    ip = ipaddress.IPv4Address(url.hostname or "")
    if not (
        (local and ip.is_loopback)
        or any(
            ip in ipaddress.ip_network(block)
            for block in ("10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16")
        )
    ):
        raise ValueError
    return url


def control(url, cmd, link=""):
    extra = {
        "SetAVTransportURI": f"<CurrentURI>{escape(link)}</CurrentURI><CurrentURIMetaData></CurrentURIMetaData>",
        "Play": "<Speed>1</Speed>",
        "Stop": "",
    }[cmd]
    body = f"""<?xml version="1.0" encoding="utf-8"?><s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" s:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/"><s:Body><u:{cmd} xmlns:u="{SERVICE}"><InstanceID>0</InstanceID>{extra}</u:{cmd}></s:Body></s:Envelope>"""
    conn = HTTPConnection(url.hostname, url.port or 80, timeout=4)
    try:
        conn.request(
            "POST",
            url.path,
            body.encode(),
            {
                "Content-Type": 'text/xml; charset="utf-8"',
                "SOAPACTION": f'"{SERVICE}#{cmd}"',
            },
        )
        response = conn.getresponse()
        if response.status != 200 or b"Fault" in response.read(16384):
            raise OSError
    finally:
        conn.close()
