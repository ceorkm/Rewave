# SPDX-License-Identifier: GPL-3.0-or-later
from pathlib import Path
import re, unicodedata, json, uuid
import heapq
import os
from urllib.parse import urlencode, quote
from PySide6.QtNetwork import QNetworkAccessManager, QNetworkRequest
from timedtext import cues
from PySide6.QtCore import QObject, Signal, Slot, QUrl, QThreadPool, Qt
from PySide6.QtWidgets import QApplication, QFileDialog


def tokens(s):
    return re.findall(r"[^\W_]+", unicodedata.normalize("NFKC", s).casefold())


# Only expand the final search term locally. Provider requests use the
# reviewed title without any language expansion.
LANGUAGES = {
    word: aliases
    for group in (
        "en eng english", "fr fre fra french français", "es spa spanish español",
        "ar ara arabic العربية", "ja jpn japanese 日本語", "zh zho chi chinese 中文",
        "de deu ger german deutsch", "pt por portuguese português",
        "it ita italian italiano", "ko kor korean 한국어", "hi hin hindi हिन्दी",
        "ru rus russian русский", "tr tur turkish türkçe", "nl nld dut dutch nederlands",
    )
    for aliases in (frozenset(group.split()),)
    for word in aliases
}


def local_tokens(text):
    normalized = unicodedata.normalize("NFKC", text).casefold()
    # Keep combining marks within words in scripts such as Devanagari.
    return "".join(c if c.isalnum() or unicodedata.category(c).startswith("M")
                   else " " for c in normalized).split()


def matches(folder, terms, cancelled):
    required = set(terms[:-1])
    last = LANGUAGES.get(terms[-1], {terms[-1]})
    with os.scandir(folder) as entries:
        for entry in entries:
            if cancelled():
                break
            stem, ext = os.path.splitext(entry.name)
            if ext.lower() not in (".srt", ".vtt", ".lrc", ".ass", ".ssa"):
                continue
            words = set(local_tokens(stem))
            if required <= words and not last.isdisjoint(words) and entry.is_file(follow_symlinks=False):
                yield entry.name


class Lookup(QObject):
    found = Signal("QStringList")
    message = Signal(str, bool)
    selected = Signal()
    scanned = Signal(int, object, str)

    def __init__(self, desk):
        super().__init__()
        self.desk = desk
        self.generation = 0
        self.pool = QThreadPool(self)
        self.pool.setMaxThreadCount(1)
        self.pool.setExpiryTimeout(1500)
        self.scanned.connect(self.deliver, Qt.QueuedConnection)
        self.network = None
        self.reply = None
        self.items = []

    @Slot(str)
    def choose(self, title):
        if QApplication.platformName() == "offscreen":
            return
        folder = QFileDialog.getExistingDirectory(None, "Search a caption folder")
        if folder:
            self.search(Path(folder), title)

    def search(self, path, title):
        self.shutdown()
        self.found.emit([])
        terms = local_tokens(title)
        if not terms:
            return self.message.emit("Enter a title or language", False)
        generation = self.generation
        self.message.emit("Searching folder…", True)

        def scan():
            try:
                names = heapq.nsmallest(
                    101, matches(path, terms, lambda: generation != self.generation),
                    key=lambda name: (name.casefold(), name),
                )
                message = "Showing the first 100 matches" if len(names) > 100 else (
                    "Select a caption file." if names else "No matching files.")
                items = [path / name for name in names[:100]]
            except OSError:
                items, message = [], "Cannot read caption folder"
            if generation == self.generation:
                self.scanned.emit(generation, items, message)

        self.pool.start(scan)

    @Slot(int, object, str)
    def deliver(self, generation, items, message):
        if generation == self.generation:
            self.items = items
            self.found.emit([p.name for p in items])
            self.message.emit(message, False)

    @Slot(str)
    def online(self, title):
        safe = " ".join(tokens(title))[:128].strip()
        if not safe:
            return self.message.emit("Enter a title first", False)
        params = {
            "q": f'title:("{safe}") AND mediatype:movies AND (format:"SubRip" OR format:"Web Video Text Tracks")',
            "fl[]": ["identifier", "title"],
            "rows": 40,
            "output": "json",
        }
        self.get(
            "https://archive.org/advancedsearch.php?" + urlencode(params, doseq=True),
            "titles",
        )

    def get(self, address, stage):
        self.shutdown()
        self.found.emit([])
        self.message.emit(
            {
                "titles": "Searching Internet Archive…",
                "files": "Checking available captions…",
                "text": "Reading captions…",
            }[stage],
            True,
        )
        if self.network is None:
            self.network = QNetworkAccessManager(self)
        request = QNetworkRequest(QUrl(address))
        request.setTransferTimeout(12000)
        request.setRawHeader(b"User-Agent", b"Rewave/0.1 (desktop caption search)")
        for attr in (
            QNetworkRequest.CookieLoadControlAttribute,
            QNetworkRequest.CookieSaveControlAttribute,
            QNetworkRequest.AuthenticationReuseAttribute,
        ):
            request.setAttribute(attr, QNetworkRequest.Manual)
        request.setAttribute(
            QNetworkRequest.RedirectPolicyAttribute,
            QNetworkRequest.UserVerifiedRedirectPolicy,
        )
        reply = self.reply = self.network.get(request)

        def redirect(url):
            target = reply.url().resolved(url)
            host = target.host().lower()
            if (
                target.scheme() == "https"
                and (host == "archive.org" or host.endswith(".archive.org"))
                and not target.userInfo()
                and target.port(443) == 443
            ):
                reply.redirectAllowed()
            else:
                reply.abort()

        reply.redirected.connect(redirect)

        def limit():
            if reply.bytesAvailable() > 4000000:
                reply.abort()

        reply.readyRead.connect(limit)

        def done():
            reply.deleteLater()
            if self.reply is not reply:
                return
            self.reply = None
            if (
                reply.attribute(QNetworkRequest.HttpStatusCodeAttribute) != 200
                or reply.error() != reply.NetworkError.NoError
                or reply.bytesAvailable() > 4000000
            ):
                return self.message.emit(
                    "Could not load this result. Try another title.", False
                )
            try:
                self.parse(stage, address, bytes(reply.readAll()))
            except (
                OSError,
                ValueError,
                TypeError,
                AttributeError,
                KeyError,
                RecursionError,
            ):
                self.message.emit("No readable captions in this result.", False)

        reply.finished.connect(done)

    def parse(self, stage, address, data):
        if stage == "text":
            path = Path(self.desk.temp.name) / (
                uuid.uuid4().hex + "." + address.rsplit(".", 1)[1].lower()
            )
            try:
                path.write_bytes(data)
                rows = cues(path)
                if not rows:
                    raise ValueError
                self.message.emit("", False)
                self.desk.words.emit(rows)
                self.selected.emit()
            finally:
                path.unlink(missing_ok=True)
            return
        result = json.loads(data)
        labels = []
        self.items = []
        if stage == "titles":
            for doc in result["response"]["docs"][:40]:
                key = doc["identifier"]
                if not re.fullmatch("[A-Za-z0-9_.-]{1,100}", key) or key.startswith(
                    "."
                ):
                    continue
                labels.append(str(doc.get("title") or key)[:160])
                self.items.append(("files", "https://archive.org/metadata/" + key))
        else:
            if result.get("is_dark") or result.get("metadata", {}).get(
                "access-restricted-item"
            ) in (True, "true"):
                raise ValueError
            base = "https://archive.org/download/" + address.rsplit("/", 1)[1] + "/"
            for f in result["files"]:
                name = f["name"]
                if (
                    f.get("private")
                    or len(name) > 240
                    or "/" in name
                    or chr(92) in name
                    or not name.lower().endswith((".vtt", ".srt"))
                ):
                    continue
                labels.append(name)
                self.items.append(("text", base + quote(name, safe="")))
                if len(labels) >= 100:
                    break
        self.found.emit(labels)
        self.message.emit(
            (
                "Choose a matching film."
                if stage == "titles"
                else "Select a caption file to load."
            )
            if labels
            else "No available matches. Try a different title.",
            False,
        )

    @Slot(int)
    def use(self, i):
        if 0 <= i < len(self.items):
            item = self.items[i]
            if isinstance(item, tuple):
                self.get(item[1], item[0])
            else:
                self.desk.load(QUrl.fromLocalFile(str(item)))
                self.selected.emit()

    @Slot()
    def shutdown(self):
        self.generation += 1
        self.pool.clear()
        self.items = []
        if self.reply:
            old, self.reply = self.reply, None
            old.abort()
