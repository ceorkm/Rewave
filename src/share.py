# SPDX-License-Identifier: GPL-3.0-or-later
"""Explicit, temporary, single-client sessions on trusted private networks."""
from renderer import target, control
from http.client import HTTPException
import shutil, os
import ipaddress, secrets, threading, re, mimetypes
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import quote
from PySide6.QtCore import QObject, QTimer, Signal, Slot, QUrl
from PySide6.QtNetwork import QNetworkInterface

PICKER = b"""<!doctype html><meta name=viewport content="width=device-width,initial-scale=1"><title>Send to Rewave</title>
<style>body{background:#18181a;color:white;text-align:center;font:17px system-ui;padding-top:18vh}input,button{font:inherit;background:#353539;color:white;border:0;padding:14px;border-radius:12px;max-width:85%}</style>
<h2>Send to Rewave</h2><input type=file accept="video/*,audio/*" id=pick><p><button id=send>Send file</button></p><p id=msg>One audio or video file up to 2 GB</p>
<script>send.onclick=()=>{const f=pick.files[0];if(!f||f.size>2000000000||!f.size){msg.textContent="Choose one file up to 2 GB";return}
send.disabled=true;const x=new XMLHttpRequest();x.open("POST",location.href);x.setRequestHeader("X-Format",f.name.split(".").pop().toLowerCase().replace(/[^a-z0-9]/g,""));
x.upload.onprogress=e=>msg.textContent=Math.floor(e.loaded*100/f.size)+"%";
x.onload=()=>{msg.textContent=x.status===201?"Saved to Rewave":"File not accepted";send.disabled=x.status===201};
x.onerror=()=>msg.textContent="Connection ended";x.send(f)}</script>"""
REMOTE = b"""<!doctype html><meta name=viewport content="width=device-width,initial-scale=1"><title>Rewave</title>
<style>body{background:#18181a;color:white;text-align:center;font:18px system-ui;padding-top:20vh}button{font:inherit;color:white;background:#353539;border:none;border-radius:32px;padding:16px;margin:4px}button:active{background:#656569}</style>
<h2>Rewave</h2><button onclick="send('back')">-10s</button><button onclick="send('toggle')">Play / pause</button><button onclick="send('forward')">+10s</button><p id="msg"></p>
<script>async function send(action){try{let r=await fetch(location.href,{method:'POST',body:action});if(!r.ok)throw Error();msg.textContent=''}catch{msg.textContent='Session ended'}}</script>"""


def private(addr):
    ip = ipaddress.ip_address(addr)
    return ip.version == 4 and any(
        ip in ipaddress.ip_network(block)
        for block in ("10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16")
    )


class Server(ThreadingHTTPServer):
    daemon_threads = True

    def get_request(self):
        sock, peer = super().get_request()
        sock.settimeout(6)
        return sock, peer


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def allowed(self):
        s = self.server
        peer = self.client_address[0]
        if (
            s.closed.is_set()
            or self.headers.get("Host") != s.host
            or not secrets.compare_digest(self.path.encode(), s.key.encode())
            or self.headers.get("Origin", "http://" + s.host) != "http://" + s.host
            or (not private(peer) and peer != "127.0.0.1")
        ):
            return False
        with s.lock:
            if not s.peer:
                s.peer = peer
            return s.peer == peer

    def end_headers(self):
        self.send_header("Cache-Control", "no-store")
        self.send_header("Referrer-Policy", "no-referrer")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("X-Frame-Options", "DENY")
        super().end_headers()

    def upload(self, s):
        length = self.headers.get("Content-Length", "")
        ext = self.headers.get("X-Format", "")
        if (
            ext
            not in "mp4 mkv mov m4v avi webm flv wmv ts m2ts mpg mpeg mxf ogv mp3 wav aac ogg m4a m4b flac opus aiff aif wma alac wv dsf dff".split()
            or not re.fullmatch(r"[0-9]{1,10}", length)
            or not 0 < int(length) <= 2000000000
        ):
            return self.send_error(400)
        with s.lock:
            if s.sending:
                return self.send_error(409)
            s.sending = True
        total = int(length)
        tmp = s.path / ("." + secrets.token_hex(12) + ".partial")
        dest = s.path / ("Received-" + secrets.token_hex(5) + "." + ext)
        try:
            s.path.mkdir(parents=True, exist_ok=True)
            if shutil.disk_usage(s.path).free < total + 64000000:
                raise OSError
            mark = -1
            with tmp.open("xb") as out:
                while out.tell() < total:
                    if s.closed.is_set():
                        return
                    block = self.rfile.read(min(131072, total - out.tell()))
                    if not block:
                        raise OSError
                    out.write(block)
                    pct = out.tell() * 100 // total
                    if pct != mark:
                        mark = pct
                        s.owner.event.emit(s, str(mark))
            if s.closed.is_set():
                return
            try:
                os.link(tmp, dest)
            except FileExistsError:
                raise
            except OSError:
                if dest.exists() or dest.is_symlink():
                    raise FileExistsError
                try:
                    shutil.copy2(tmp, dest)
                except OSError:
                    dest.unlink(missing_ok=True)
                    raise
            s.owner.event.emit(s, "received")
            self.send_response(201)
            self.end_headers()
        except OSError:
            if not s.closed.is_set():
                s.owner.event.emit(s, "interrupted")
        finally:
            with s.lock:
                s.sending = False
            tmp.unlink(missing_ok=True)

    def do_POST(self):
        s = self.server
        if s.mode == "Receive" and self.allowed():
            return self.upload(s)
        if (
            not self.allowed()
            or s.mode != "Remote"
            or self.headers.get("Content-Length") not in ("4", "6", "7")
        ):
            return self.send_error(403)
        action = self.rfile.read(int(self.headers["Content-Length"]))
        if action not in (b"toggle", b"back", b"forward"):
            return self.send_error(400)
        s.owner.event.emit(s, action.decode())
        self.send_response(204)
        self.end_headers()

    def do_HEAD(self):
        self.do_GET()

    def do_GET(self):
        if not self.allowed():
            return self.send_error(404)
        s = self.server
        if s.mode in ("Remote", "Receive"):
            page = PICKER if s.mode == "Receive" else REMOTE
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(page)))
            self.end_headers()
            if self.command == "GET":
                self.wfile.write(page)
            return
        try:
            now = s.path.stat()
            if s.path.is_symlink() or (
                now.st_dev,
                now.st_ino,
                now.st_size,
                now.st_mtime_ns,
            ) != (s.stat.st_dev, s.stat.st_ino, s.stat.st_size, s.stat.st_mtime_ns):
                return self.send_error(410)
            f = s.path.open("rb")
        except OSError:
            return self.send_error(410)
        with f:
            size = s.stat.st_size
            first, last = 0, size - 1
            partial = self.headers.get("Range") if s.mode == "Play in browser" else None
            if partial:
                m = re.fullmatch(r"bytes=(\d{1,18})-(\d{0,18})", partial)
                if not m:
                    return self.send_error(416)
                first = int(m[1])
                last = min(last, int(m[2] or last))
                if first > last:
                    return self.send_error(416)
            sending = False
            if s.mode == "Send file" and self.command == "GET":
                with s.lock:
                    if s.sending:
                        return self.send_error(409)
                    s.sending = True
                    sending = True
            try:
                self.send_response(206 if partial else 200)
                if partial:
                    self.send_header("Content-Range", f"bytes {first}-{last}/{size}")
                self.send_header(
                    "Accept-Ranges", "bytes" if s.mode == "Play in browser" else "none"
                )
                self.send_header("Content-Length", str(last - first + 1))
                mime = mimetypes.guess_type(s.path.name)[0] or ""
                if s.mode == "Send file" or not mime.startswith(("audio/", "video/")):
                    mime = "application/octet-stream"
                    self.send_header(
                        "Content-Disposition",
                        "attachment; filename*=UTF-8''" + quote(s.path.name),
                    )
                self.send_header("Content-Type", mime)
                self.end_headers()
                if self.command == "HEAD":
                    return
                f.seek(first)
                mark = -1
                while f.tell() <= last and not s.closed.is_set():
                    buf = f.read(min(131072, last + 1 - f.tell()))
                    if not buf:
                        if sending:
                            raise OSError
                        return
                    self.wfile.write(buf)
                    progress = 100 * f.tell() // size
                    if progress != mark and s.mode == "Send file":
                        mark = progress
                        s.owner.event.emit(s, str(mark))
                if s.mode == "Send file" and last == size - 1 and not s.closed.is_set():
                    s.owner.event.emit(s, "done")
            except OSError:
                if sending and not s.closed.is_set():
                    s.owner.event.emit(s, "interrupted")
            finally:
                if sending:
                    with s.lock:
                        s.sending = False


class Share(QObject):
    event = Signal(object, str)
    action = Signal(str)
    changed = Signal(str, str)

    def __init__(self, desk):
        super().__init__()
        self.desk = desk
        self.server = None
        self.timer = QTimer(self)
        self.timer.setSingleShot(True)
        self.timer.timeout.connect(self.stop)
        self.event.connect(self.receive)

    @Slot(result="QStringList")
    def addresses(self):
        return [
            a.toString()
            for a in QNetworkInterface.allAddresses()
            if a.toIPv4Address() and ":" not in a.toString() and private(a.toString())
        ]

    @Slot(str, str, QUrl)
    def cast(self, addr, address, url):
        self.stop()
        try:
            if addr not in self.addresses():
                raise ValueError
            tv = target(address)
        except ValueError:
            return self.changed.emit("", "Check private TV address")
        self.begin(addr, "Play in browser", url, tv)

    def send(self, s):
        try:
            control(s.tv, "SetAVTransportURI", "http://" + s.host + s.key)
            if not s.closed.is_set():
                control(s.tv, "Play")
                s.started = True
                if not s.closed.is_set():
                    self.event.emit(s, "casting")
        except (OSError, HTTPException, ValueError, UnicodeError):
            if not s.closed.is_set():
                self.event.emit(s, "failed")

    @Slot(str, str, QUrl)
    def start(self, addr, mode, url):
        self.stop()
        if addr not in self.addresses():
            return self.changed.emit("", "Choose a private network")
        self.begin(addr, mode, url)

    def begin(self, addr, mode, url, tv=None):
        if mode not in ("Remote", "Send file", "Receive", "Play in browser"):
            return
        path = (
            self.desk.folder / "Transfers"
            if mode == "Receive"
            else Path(url.toLocalFile())
        )
        try:
            if mode not in ("Remote", "Receive") and (
                not url.isLocalFile() or path.is_symlink() or not path.is_file()
            ):
                return self.changed.emit("", "Choose a local file first")
            stat = path.stat() if mode not in ("Remote", "Receive") else None
            s = Server((addr, 0), Handler)
        except OSError:
            return self.changed.emit("", "Could not start sharing")
        s.owner = self
        s.key = "/" + secrets.token_urlsafe(24)
        s.host = f"{addr}:{s.server_port}"
        s.tv = tv
        s.started = False
        s.peer = tv.hostname if tv else None
        s.sending = False
        s.mode = mode
        s.path = path
        s.stat = stat
        s.closed = threading.Event()
        s.lock = threading.Lock()
        self.server = s
        self.link = "http://" + s.host + s.key
        threading.Thread(target=s.serve_forever, args=(0.04,), daemon=True).start()
        self.timer.start(600000 if mode != "Play in browser" else 10800000)
        self.changed.emit(
            self.link, "Contacting TV…" if tv else "Waiting for one device"
        )
        if tv:
            threading.Thread(target=self.send, args=(s,), daemon=True).start()

    @Slot(object, str)
    def receive(self, s, msg):
        if s is not self.server:
            return
        if msg in ("received", "interrupted"):
            self.stop()
            self.changed.emit(
                "",
                "Saved in Transfers" if msg == "received" else "Transfer interrupted",
            )
        elif msg == "casting":
            self.changed.emit(self.link, "TV accepted playback")
        elif msg == "failed":
            self.stop()
            self.changed.emit("", "TV did not accept playback")
        elif msg == "done":
            self.stop()
            self.changed.emit("", "File sent")
        elif msg.isdigit():
            self.changed.emit(
                self.link, msg + ("% received" if s.mode == "Receive" else "% sent")
            )
        else:
            self.action.emit(msg)

    @Slot()
    def stop(self):
        self.timer.stop()
        s, self.server = self.server, None
        if s:
            s.closed.set()
            s.shutdown()
            s.server_close()
            if s.tv and s.started:

                def release():
                    try:
                        control(s.tv, "Stop")
                    except (OSError, HTTPException, ValueError, UnicodeError):
                        pass

                threading.Thread(target=release, daemon=True).start()
        self.changed.emit("", "")
