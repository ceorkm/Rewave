# SPDX-License-Identifier: GPL-3.0-or-later
"""Build an offline study note from an explicit passage and local tracks."""
import html, itertools, json, os, sqlite3, subprocess, tempfile, time, uuid, zipfile
from contextlib import closing
from pathlib import Path
from PySide6.QtCore import QThread, QUrl, Signal, Slot
from PySide6.QtWidgets import QApplication, QFileDialog


def deck_file(temp, term, meaning, sentence, sound, still):
    import genanki

    model = genanki.Model(
        1987024532,
        "Rewave passage",
        fields=[
            dict(name=name)
            for name in ("Word", "Sentence", "Meaning", "Audio", "Still")
        ],
        templates=[
            dict(
                name="Recall",
                qfmt="{{Word}}<p>{{Sentence}}</p>{{Audio}}",
                afmt="{{FrontSide}}<hr id=answer>{{Meaning}}<p>{{Still}}</p>",
            )
        ],
        css=".card {font-family:sans-serif;text-align:center;font-size:21px} img{max-width:100%}",
    )

    def plain(s):
        return (
            html.escape(s)
            .replace("[", "&#91;")
            .replace("]", "&#93;")
            .replace("\n", "<br>")
        )

    fields = [
        plain(term),
        plain(sentence),
        plain(meaning),
        f"[sound:{sound.name}]" if sound else "",
        f'<img src="{still.name}">' if still else "",
    ]
    deck = genanki.Deck(1987024531, "Rewave")
    deck.add_note(
        genanki.Note(model=model, fields=fields, guid=genanki.guid_for(term, sentence))
    )
    database = temp / "collection.anki2"
    # Own the database lifetime so no sentence remains in the system temp folder.
    with closing(sqlite3.connect(database)) as conn:
        now = time.time()
        genanki.Package(deck).write_to_db(
            conn.cursor(), now, itertools.count(int(now * 1000))
        )
        conn.commit()
    path = temp / "card.apkg"
    with zipfile.ZipFile(path, "x") as package:
        package.write(database, database.name)
        media = {}
        for item in (sound, still):
            if item:
                index = str(len(media))
                media[index] = item.name
                package.write(item, index)
        package.writestr("media", json.dumps(media))
    return path


class Study(QThread):
    done = Signal(str, str)

    def __init__(self, desk, exe):
        super().__init__(desk)
        self.desk = desk
        self.exe = exe
        self.done.connect(self.complete)

    @Slot(str, str)
    def complete(self, path, message):
        if path:
            self.desk.last = Path(path)

    @Slot(str, result=str)
    def lookup(self, term):
        if QApplication.platformName() == "offscreen":
            return ""
        filename, _ = QFileDialog.getOpenFileName(
            None, "Open glossary", "", "Glossary (*.tsv *.txt)"
        )
        if not filename:
            return ""
        try:
            return self.find(Path(filename), term)
        except (ValueError, OSError):
            return ""

    @staticmethod
    def find(path, term):
        if path.stat().st_size > 16000000:
            raise ValueError
        with path.open(encoding="utf-8-sig") as f:
            for line in f:
                key, sep, value = line.partition("\t")
                if sep and key.strip().casefold() == term.strip().casefold():
                    return value.strip()[:2048]
        return ""

    @Slot(QUrl, str, str, str, float, float, int, int, result=bool)
    def save(self, url, term, meaning, sentence, lo, hi, sound, still):
        if (
            self.isRunning()
            or self.desk.job
            or not url.isLocalFile()
            or not Path(url.toLocalFile()).is_file()
            or not 0 <= lo < hi <= 2**44
            or hi - lo > 60000
            or not all(s.strip() for s in (term, meaning, sentence))
            or len(term) > 128
            or len(meaning) > 2048
            or len(sentence) > 8192
        ):
            return False
        self.request = (
            url.toLocalFile(),
            term.strip(),
            meaning.strip(),
            sentence,
            lo,
            hi,
            sound,
            still,
        )
        self.folder = self.desk.folder / "Study"
        self.ffmpeg = self.exe("ffmpeg")
        self.start(QThread.LowPriority)
        return True

    @Slot()
    def cancel(self):
        self.requestInterruption()

    def shutdown(self):
        self.cancel()
        self.wait()

    def check(self):
        if self.isInterruptionRequested():
            raise InterruptedError

    def extract(self, source, start, options, path):
        self.check()
        if not self.ffmpeg:
            raise FileNotFoundError
        args = [
            self.ffmpeg,
            "-nostdin",
            "-v",
            "error",
            "-n",
            "-threads",
            "2",
            "-filter_threads",
            "1",
            "-ss",
            str(start / 1000),
            "-protocol_whitelist",
            "file,pipe",
            "-i",
            source,
            *options,
            str(path),
        ]
        with subprocess.Popen(
            args,
            stdin=subprocess.DEVNULL,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        ) as p:
            deadline = time.monotonic() + 30
            try:
                while p.poll() is None:
                    self.check()
                    if time.monotonic() > deadline:
                        raise TimeoutError
                    time.sleep(0.04)
            finally:
                if p.poll() is None:
                    p.kill()
            if p.wait() or not path.stat().st_size:
                raise OSError

    def run(self):
        source, word, meaning, sentence, lo, hi, a, v = self.request
        try:
            self.folder.mkdir(parents=True, exist_ok=True)
            with tempfile.TemporaryDirectory(dir=self.folder, prefix=".study-") as tmp:
                temp = Path(tmp)
                name = "rewave-" + uuid.uuid4().hex
                sound = temp / (name + ".mp3") if a >= 0 else None
                still = temp / (name + ".jpg") if v >= 0 else None
                if sound:
                    self.extract(
                        source,
                        lo,
                        [
                            "-map",
                            f"0:a:{a}",
                            "-t",
                            str((hi - lo) / 1000),
                            "-ac",
                            "1",
                            "-b:a",
                            "96k",
                        ],
                        sound,
                    )
                if still:
                    self.extract(
                        source,
                        (lo + hi) / 2,
                        [
                            "-map",
                            f"0:v:{v}",
                            "-frames:v",
                            "1",
                            "-vf",
                            "scale='min(720,iw)':-2",
                            "-update",
                            "1",
                        ],
                        still,
                    )
                self.check()
                card = deck_file(temp, word, meaning, sentence, sound, still)
                self.check()
                dest = self.folder / ("Card " + name[-12:] + ".apkg")
                try:
                    os.link(card, dest)
                except OSError:
                    f = dest.open("xb")
                    try:
                        with f, card.open("rb") as src:
                            while block := src.read(65536):
                                self.check()
                                f.write(block)
                    except OSError:
                        dest.unlink(missing_ok=True)
                        raise
            self.done.emit(str(dest), "Saved to Study")
        except InterruptedError:
            self.done.emit("", "Canceled")
        except ImportError:
            self.done.emit("", "Install genanki to save cards")
        except Exception:
            self.done.emit("", "Couldn’t save this card")
