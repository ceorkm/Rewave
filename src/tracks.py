# SPDX-License-Identifier: GPL-3.0-or-later
"""Track choices with optional local subtitle disposition checks."""
import json
from collections import Counter
from PySide6.QtCore import QObject, Slot, QLocale, QSettings, QProcess, QTimer, Signal
from PySide6.QtMultimedia import QMediaMetaData, QMediaPlayer


def language(meta):
    value = meta.value(QMediaMetaData.Language)
    if isinstance(value, str):
        value = QLocale.codeToLanguage(value)
    if not isinstance(value, QLocale.Language) or value in (
        QLocale.Language.AnyLanguage,
        QLocale.Language.C,
    ):
        return "", ""
    return QLocale.languageToCode(value), QLocale.languageToString(value)


class Tracks(QObject):
    flagsReady = Signal(bool)

    def __init__(self, studio, a, b, ffprobe=None):
        super().__init__(studio)
        self.studio = studio
        self.decks = (a, b)
        self.applied = set()
        self.closing = False
        self.ffprobe = ffprobe
        self.jobs = {}
        self.flags = {}
        self.manual = set()
        for deck in self.decks:
            deck.sourceChanged.connect(
                lambda *args, player=deck: self.reset(player)
            )
            deck.mediaStatusChanged.connect(
                lambda status, player=deck: self.restore(player, status)
            )

    def reset(self, deck):
        self.applied.discard(deck)
        self.manual.discard(deck)
        self.flags.pop(deck, None)
        job = self.jobs.pop(deck, None)
        if job:
            job.kill()

    def shutdown(self):
        self.closing = True
        for deck in self.decks:
            self.reset(deck)
        for job in self.findChildren(QProcess):
            if job.state() != QProcess.NotRunning:
                job.waitForFinished(1000)

    def inspect(self, deck):
        url = deck.source()
        count = len(deck.subtitleTracks())
        if (self.closing or not count or not self.ffprobe or not url.isLocalFile() or url.authority()
                or deck in self.jobs or deck in self.flags):
            return
        job = self.jobs[deck] = QProcess(self)
        job.setStandardErrorFile(QProcess.nullDevice())
        timer = QTimer(job)
        timer.setSingleShot(True)
        timer.timeout.connect(job.kill)

        def done(code, *_):
            timer.stop()
            job.deleteLater()
            if self.jobs.get(deck) is not job:
                return
            del self.jobs[deck]
            if deck.source() != url:
                return
            self.flags[deck] = set()
            if code:
                return
            try:
                rows = json.loads(bytes(job.read(65537)))["streams"]
                if len(rows) != count or count != len(deck.subtitleTracks()):
                    return
                self.flags[deck] = {i for i, row in enumerate(rows)
                                    if row.get("disposition", {}).get("forced") == 1}
            except (ValueError, TypeError, KeyError, AttributeError, RecursionError):
                return
            pref = self.preference(True)
            if pref.startswith("forced:") and deck not in self.manual:
                for i, meta in enumerate(deck.subtitleTracks()):
                    if i in self.flags[deck] and language(meta)[0] == pref[7:]:
                        deck.setActiveSubtitleTrack(i)
                        break
            self.flagsReady.emit(deck is self.decks[1])

        job.finished.connect(done)
        job.errorOccurred.connect(lambda e: done(1) if e == QProcess.FailedToStart else None)
        timer.start(4000)
        job.start(self.ffprobe, ["-v", "error", "-protocol_whitelist", "file,pipe",
            "-select_streams", "s", "-show_entries", "stream_disposition=forced",
            "-of", "json", url.toLocalFile()])

    def restore(self, deck, status):
        if self.closing or status != QMediaPlayer.LoadedMedia or deck in self.applied:
            return
        self.applied.add(deck)
        for text in (False, True):
            pref = self.preference(text)
            if not pref:
                continue
            if text and pref.startswith("forced:"):
                if deck not in self.manual:
                    deck.setActiveSubtitleTrack(-1)
                    self.inspect(deck)
                continue
            if text and pref == "off":
                deck.setActiveSubtitleTrack(-1)
                continue
            entries = deck.subtitleTracks() if text else deck.audioTracks()
            active = deck.activeSubtitleTrack() if text else deck.activeAudioTrack()
            if 0 <= active < len(entries) and language(entries[active])[0] == pref:
                continue
            for i, meta in enumerate(entries):
                if language(meta)[0] == pref:
                    if text:
                        deck.setActiveSubtitleTrack(i)
                    else:
                        deck.setActiveAudioTrack(i)
                    break

    @Slot(result="QVariantList")
    def sessionTracks(self):
        return [[deck.activeAudioTrack(), deck.activeSubtitleTrack()] for deck in self.decks]

    @Slot("QVariantList", result=bool)
    def restoreSessionTracks(self, pairs):
        if len(pairs) != len(self.decks):
            return False
        for deck, pair in zip(self.decks, pairs):
            if not isinstance(pair, list) or len(pair) != 2:
                return False
            for index, entries in zip(pair, (deck.audioTracks(), deck.subtitleTracks())):
                if type(index) is not int or not -1 <= index < len(entries):
                    return False
        for deck, (audio, subtitle) in zip(self.decks, pairs):
            # Explicit session choices win over a pending language lookup.
            self.manual.add(deck)
            self.applied.add(deck)
            if audio != deck.activeAudioTrack():
                deck.setActiveAudioTrack(audio)
            if subtitle != deck.activeSubtitleTrack():
                deck.setActiveSubtitleTrack(subtitle)
        return self.sessionTracks() == pairs

    @Slot(bool, result=str)
    def preference(self, text):
        value = self.studio.settings.value(
            "languages/subtitles" if text else "languages/audio", ""
        )
        return value if isinstance(value, str) else ""

    @Slot(bool, bool, result="QVariantList")
    def options(self, second, text):
        deck = self.decks[int(second)]
        entries = deck.subtitleTracks() if text else deck.audioTracks()
        if text:
            self.inspect(deck)
        rows = [dict(id=-1, code="off", label="Off")] if text else []
        for index, meta in enumerate(entries):
            code, name = language(meta)
            title = meta.stringValue(QMediaMetaData.Title).strip()[:128]
            label = (
                " · ".join(dict.fromkeys(filter(None, [name, title])))
                or f"Track {index+1}"
            )
            if text and index in self.flags.get(deck, ()):
                label += " · Forced"
                if code:
                    code = "forced:" + code
            rows.append(dict(id=index, code=code, label=label))
        counts = Counter(row["label"] for row in rows)
        for row in rows:
            if counts[row["label"]] > 1 and row["id"] >= 0:
                row["label"] += f' · Track {row["id"] + 1}'
        return rows

    @Slot(str, result=str)
    def displayName(self, code):
        if code == "off":
            return "Off"
        if code.startswith("forced:"):
            return self.displayName(code[7:]) + " · Forced"
        language_id = QLocale.codeToLanguage(code)
        return (
            QLocale.languageToString(language_id)
            if language_id != QLocale.Language.AnyLanguage
            else ""
        )

    @Slot(bool, bool, int, result=bool)
    def choose(self, second, text, index):
        player = self.decks[int(second)]
        if text and -1 <= index < len(player.subtitleTracks()):
            self.manual.add(player)
            player.setActiveSubtitleTrack(index)
            return player.activeSubtitleTrack() == index
        if not text and 0 <= index < len(player.audioTracks()):
            player.setActiveAudioTrack(index)
            return player.activeAudioTrack() == index
        return False

    @Slot(bool, bool, str, result=bool)
    def prefer(self, second, text, code):
        if code and not any(row["code"] == code for row in self.options(second, text)):
            return False
        settings = self.studio.settings
        key = "languages/subtitles" if text else "languages/audio"
        if code:
            settings.setValue(key, code)
        else:
            settings.remove(key)
        settings.sync()
        return settings.status() == QSettings.NoError
