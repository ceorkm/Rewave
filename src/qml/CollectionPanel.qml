import QtQuick
import QtQuick.Shapes
import QtQuick.Controls

Popup {
    id: panel
    objectName: "collectionPanel"
    property var songs: []
    property var ratings: ({})
    property var excluded: ({})
    property bool editing: false
    property bool preview: false
    property bool writing: false
    property bool busy: false
    property bool reopen: false
    property bool saved: false
    property string note: ""
    property string cover: ""
    property string order: "Queue"
    property int stars: 0
    property var changes: ({
            artist: artist.text.trim(),
            album: album.text.trim(),
            genre: genre.text.trim(),
            title: titleField.text.trim()
        })
    function minutes(text) {
        if (!text) return 0;
        if (!/^[0-9]{1,4}(:[0-5][0-9])?$/.test(text)) return -1;
        const parts = text.split(":");
        return (Number(parts[0]) * 60 + Number(parts[1] || 0)) * 1000;
    }
    readonly property int lower: minutes(minimum.text)
    readonly property real upper: maximum.text ? minutes(maximum.text) : Infinity
    readonly property string durationError: lower < 0 || upper < 0 ? "Use minutes or m:ss" :
                                            lower > upper ? "Start must be before the end" : ""
    // Sort once per order or metadata change, independent of filter keystrokes.
    readonly property var ordered: {
        if (order === "Queue") return songs;
        const out = songs.slice();
        if (order === "Length")
            out.sort((x, y) => (x.duration || 0) - (y.duration || 0));
        else {
            const byGenre = order === "Genre";
            out.sort((x, y) => (byGenre && (x.genre || "").localeCompare(y.genre || "")) ||
                     (x.album || "").localeCompare(y.album || "") ||
                     (x.disc || 0) - (y.disc || 0) || (x.trackNo || 0) - (y.trackNo || 0));
        }
        return out;
    }
    property var shown: {
        if (durationError) return [];
        const a = albumRule.text.toLowerCase().trim(), g = genreRule.text.toLowerCase().trim();
        const threshold = stars, scores = threshold ? ratings : null;
        const timed = minimum.text || maximum.text, lo = lower, hi = upper;
        if (!a && !g && !threshold && !timed) return ordered;
        return ordered.filter(s => (!a || (s.album || "").toLowerCase().includes(a)) &&
                (!g || (s.genre || "").toLowerCase().includes(g)) &&
                (!threshold || (scores[s.url] || 0) >= threshold) &&
                (!timed || (s.duration > 0 && s.duration >= lo && s.duration <= hi)));
    }
    property var chosen: Object.keys(excluded).length ? shown.filter(s => !excluded[s.index]) : shown
    property bool valid: chosen.length > 0 && (changes.artist || changes.genre || changes.album || changes.title || cover).length > 0
    function rate(url, n) {
        let copy = Object.assign({}, ratings);
        copy[url] = n;
        ratings = copy;
    }
    function toggleEntry(i) {
        let copy = Object.assign({}, excluded);
        if (copy[i]) delete copy[i];
        else copy[i] = true;
        excluded = copy;
    }
    function playlist() {
        if (!chosen.length)
            return;
        studio.write("m3u8", "Smart playlist", chosen, 0, 0);
    }
    function sortQueue() {
        let q = r.list.slice(), indices = songs.map(s => s.index);
        if (q.length !== snapshot.length || q.some((x, i) => x.url !== snapshot[i])) {
            note = "Queue changed. Reopen to refresh.";
            return;
        }
        let current = r.idx;
        const included = new Set(chosen.map(s => s.index));
        let sorted = chosen.concat(songs.filter(s => !included.has(s.index)));
        sorted.forEach((s, i) => {
            q[indices[i]] = s;
            if (s.index === r.idx)
                current = indices[i];
        });
        r.list = q;
        r.idx = current;
        r.bag = [];
        close();
        r.queue = true;
    }
    property var snapshot: []

    property bool filters: false
    property bool sorting: false
    property bool rating: false
    property var rules: [albumRule.text.trim(), genreRule.text.trim(), minimum.text ? "From " + minimum.text : "", maximum.text ? "Up to " + maximum.text : "", stars ? stars + "★ and up" : ""].filter(Boolean)
    property int topSize: editing ? 170 : filters ? 157 : sorting ? 111 : 76
    property real totalTime: chosen.reduce((t, item) => t + (item.duration || 0), 0)
    property string summary: chosen.length + (chosen.length === 1 ? " song" : " songs") + (totalTime ? "  ·  " + r.clock(totalTime) : "")
    readonly property bool showBottomNote: !!note && !saved && !(!songs.length && !busy && note === "Queue some local songs first.")
    function changed() {
        saved = false;
        note = "";
    }
    onChosenChanged: if (!busy && visible)
        changed()
    onChangesChanged: if (!busy && visible)
        changed()
    onCoverChanged: if (!busy && visible)
        changed()
    width: Math.min(480, parent.width - 24)
    height: Math.min(parent.height - 32, topSize + Math.max(entries.count === 0 && !busy ? 156 : 86, (filters && !editing ? songs.length : entries.count) * 62) + 84 + (showBottomNote ? 24 : 0))
    x: Math.round((parent.width - width) / 2)
    y: Math.round((parent.height - height) / 2)
    padding: 0
    modal: true
    focus: true
    Overlay.modal: Rectangle {
        color: "#56000000"
    }
    closePolicy: busy && writing ? Popup.NoAutoClose : Popup.CloseOnEscape | Popup.CloseOnPressOutside
    onAboutToShow: {
        filters = false;
        sorting = false;
        rating = false;
        if (editing) {
            albumRule.clear();
            genreRule.clear();
            minimum.clear();
            maximum.clear();
            stars = 0;
            order = "Queue";
        }
        snapshot = r.list.map(x => x.url);
        // Show queue metadata immediately while the worker reads tags.
        reopen = busy;
        busy = true;
        songs = r.list.map((row,index) => row.music && row.url.startsWith("file:") ? Object.assign({},row,{index:index}) : null).filter(Boolean);
        excluded = {};
        preview = false;
        saved = false;
        writing = false;
        note = "";
        cover = "";
        artist.clear();
        album.clear();
        genre.clear();
        titleField.clear();
        if (!reopen) collection.scan(r.list);
    }
    onClosed: {
        reopen = false;
        if (busy) collection.cancel();
        songs = [];
        snapshot = [];
        excluded = {};
        cover = "";
    }
    Connections {
        target: collection
        function onIndexed(rows) {
            if (panel.visible && !panel.reopen) panel.songs = rows;
        }
        function onMessage(msg) {
            panel.note = msg;
        }
        function onStarted() {
            panel.busy = true;
        }
        function onFinished() {
            if (panel.reopen && panel.visible) {
                panel.reopen = false;
                panel.note = "";
                collection.scan(r.list);
                return;
            }
            panel.busy = false;
            panel.writing = false;
        }
        function onWritten(path) {
            panel.saved = true;
        }
    }
    Connections {
        target: desk
        function onNotice(text) {
            if (panel.visible && (text.startsWith("Saved to Playlists") || text.startsWith("Could not save"))) {
                panel.note = text;
                panel.saved = text.startsWith("Saved");
            }
        }
    }
    background: PanelSurface { host: panel }
    component Caption: Text {
        font.pixelSize: 13
        color: "#faf9f8"
        textFormat: Text.PlainText
        elide: Text.ElideRight
    }
    component Field: TextField {
        height: 34
        color: "white"
        font.pixelSize: 13
        leftPadding: 11
        placeholderTextColor: "#a8a6a5"
        maximumLength: 200
        selectByMouse: true
        background: Rectangle {
            radius: 8
            color: "#40000000"
            border.color: parent.activeFocus ? "#99999d" : "#12ffffff"
        }
    }
    component Tool: Btn {
        width: 32
        height: 32
        sz: 18
        ink: active || hovered ? "white" : "#c9c7c7"
    }
    contentItem: Item {
        Column {
            x: 24
            y: 19
            spacing: 4
            Caption {
                text: panel.preview ? "Review changes" : panel.editing ? "Edit song tags" : "Smart playlist"
                font.pixelSize: 19
                font.weight: 600
            }
            Caption {
                width: 294
                color: "#bcb7b5"
                text: panel.busy && !panel.writing ? "Reading song details…" : panel.saved ? (panel.editing ? "Copies saved in Edits" : "Saved in Playlists") : panel.editing ? (panel.preview ? "New copies in Downloads / Rewave / Edits" : "Leave fields blank to keep existing tags") : panel.rating ? "Rate songs for this session" : panel.summary + (panel.rules.length ? "  ·  Filtered" : "")
            }
        }
        Row {
            anchors.right: parent.right
            anchors.rightMargin: 16
            y: 21
            spacing: 3
            Tool {
                visible: !panel.editing
                hint: "Filter songs"
                objectName: "showFilters"
                active: panel.filters || panel.rules.length > 0
                glyph: "M3 7H7M11 7H21M3 17H13M17 17H21M11 7A2 2 0 1 1 7 7A2 2 0 1 1 11 7M17 17A2 2 0 1 1 13 17A2 2 0 1 1 17 17"
                onClicked: {
                    panel.filters = !panel.filters;
                    panel.sorting = false;
                }
            }
            Tool {
                visible: !panel.editing
                hint: "Sort songs"
                active: panel.sorting || panel.order !== "Queue"
                glyph: "M3 6H13M3 12H11M3 18H8M17 5V19M13 15L17 19L21 15"
                onClicked: {
                    panel.sorting = !panel.sorting;
                    panel.filters = false;
                }
            }
            Tool {
                visible: !panel.editing
                hint: "Rate songs"
                active: panel.rating
                glyph: "M12 3L15 9L22 10L17 15L18 22L12 18L6 22L7 15L2 10L9 9Z"
                onClicked: panel.rating = !panel.rating
            }
            Tool {
                glyph: "M6 6L18 18M6 18L18 6"
                hint: "Close"
                visible: !panel.busy
                onClicked: panel.close()
            }
        }
        Column {
            x: 24
            y: 70
            spacing: 6
            visible: panel.filters && !panel.editing
            enabled: !panel.busy
            Row {
                spacing: 8
                Field {
                    id: albumRule
                    width: 212
                    placeholderText: "Album"
                    objectName: "albumRule"
                }
                Field {
                    id: genreRule
                    width: 212
                    placeholderText: "Genre"
                    objectName: "genreRule"
                }
            }
            Row {
                spacing: 8
                Field {
                    id: minimum
                    objectName: "minimumDuration"
                    width: 102
                    placeholderText: "From (m:ss)"
                    maximumLength: 7
                    validator: RegularExpressionValidator { regularExpression: /[0-9]{1,4}(:[0-5][0-9])?/ }
                }
                Field {
                    id: maximum
                    objectName: "maximumDuration"
                    width: 102
                    placeholderText: "To (m:ss)"
                    maximumLength: 7
                    validator: RegularExpressionValidator { regularExpression: /[0-9]{1,4}(:[0-5][0-9])?/ }
                }
                Btn {
                    text: panel.stars ? panel.stars + "★ and up" : "Any rating"
                    height: 34
                    onClicked: panel.stars = (panel.stars + 1) % 6
                }
                Btn {
                    text: "Reset"
                    height: 34
                    onClicked: {
                        albumRule.clear();
                        genreRule.clear();
                        minimum.clear();
                        maximum.clear();
                        panel.stars = 0;
                        panel.excluded = {};
                    }
                }
            }
        }
        Row {
            x: 14
            y: 66
            spacing: 3
            visible: panel.sorting && !panel.editing
            Repeater {
                model: ["Queue", "Album", "Genre", "Length"]
                Btn {
                    required property string modelData
                    text: modelData
                    active: panel.order === text
                    onClicked: {
                        panel.order = text;
                        panel.changed();
                    }
                }
            }
            Btn {
                text: "Apply to queue"
                enabled: panel.chosen.length > 0 && !panel.busy
                onClicked: panel.sortQueue()
            }
        }
        Column {
            x: 24
            y: 72
            spacing: 7
            visible: panel.editing && !panel.preview
            enabled: !panel.busy
            Row {
                spacing: 8
                Field {
                    id: artist
                    width: 212
                    placeholderText: "Artist"
                }
                Field {
                    id: album
                    width: 212
                    placeholderText: "Album"
                    objectName: "newAlbum"
                }
            }
            Row {
                spacing: 8
                Field {
                    id: genre
                    width: 150
                    placeholderText: "Genre"
                }
                Field {
                    id: titleField
                    width: 162
                    placeholderText: "Title"
                }
                Btn {
                    subtle: true
                    text: panel.cover ? "Undo cover" : "Add cover"
                    onClicked: panel.cover = panel.cover ? "" : collection.pickCover()
                }
            }
        }
        Row {
            visible: panel.preview
            y: 78
            x: 24
            spacing: 12
            Image {
                source: panel.cover
                visible: !!panel.cover
                width: 58
                height: 58
                sourceSize.width: 116
                fillMode: Image.PreserveAspectFit
            }
            Caption {
                width: panel.cover ? 360 : 430
                wrapMode: Text.Wrap
                maximumLineCount: 4
                text: ["artist", "album", "genre", "title"].filter(k => panel.changes[k]).map(k => k + " → " + panel.changes[k]).join("\n") + (panel.cover ? "   New front cover" : "")
            }
        }
        ListView {
            id: entries
            clip: true
            y: panel.topSize
            x: 14
            width: parent.width - 28
            height: parent.height - y - 84 - (panel.showBottomNote ? 24 : 0)
            model: panel.preview ? panel.chosen : panel.shown
            enabled: !panel.busy
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: ScrollBar {}
            delegate: Item {
                id: trackRow
                required property var modelData
                property bool included: !panel.excluded[modelData.index]
                property bool rateMode: panel.rating && !panel.editing
                width: entries.width
                height: 62
                Btn {
                    id: choose
                    anchors.fill: parent
                    visible: !panel.preview
                    rowStyle: true
                    hint: (trackRow.included ? "Exclude " : "Include ") + trackRow.modelData.title
                    onClicked: panel.toggleEntry(trackRow.modelData.index)
                }
                Image {
                    x: 10
                    y: 9
                    width: 44
                    height: 44
                    sourceSize: Qt.size(88, 88)
                    fillMode: Image.PreserveAspectCrop
                    id: tile
                    property string mediaUrl: trackRow.modelData.url || ""
                    property string thumb: ""
                    property bool checked: false
                    onMediaUrlChanged: {
                        thumb = "";
                        checked = false;
                    }
                    property string localArt: mediaUrl === r.original && r.cover ? r.cover : thumb
                    source: localArt || "image://covers/" + (trackRow.modelData.artIndex ?? trackRow.modelData.index % 4)
                    asynchronous: !!localArt
                    Timer {
                        interval: 240
                        running: panel.visible && !tile.localArt && !tile.checked && !!tile.mediaUrl && trackRow.y + trackRow.height > entries.contentY && trackRow.y < entries.contentY + entries.height
                        onTriggered: {
                            tile.checked = true;
                            albumArt.request(tile.mediaUrl, false);
                        }
                    }
                    Connections {
                        target: albumArt
                        function onReady(key, location, tone, main) {
                            if (!main && key === tile.mediaUrl && location)
                                tile.thumb = location;
                        }
                    }
                    opacity: trackRow.included ? 1 : .4
                }
                Column {
                    x: 67
                    y: 12
                    spacing: 4
                    opacity: trackRow.included ? 1 : .4
                    width: trackRow.rateMode ? 207 : 282
                    Caption {
                        width: parent.width
                        text: trackRow.modelData.title || "Untitled"
                        font.pixelSize: 15
                        font.weight: 550
                    }
                    Caption {
                        width: parent.width
                        color: "#b4b0b1"
                        text: [trackRow.modelData.artist, trackRow.modelData.album].filter(Boolean).join("  ·  ") || trackRow.modelData.genre || trackRow.modelData.kind || ""
                    }
                }
                Caption {
                    visible: !trackRow.rateMode
                    x: 351
                    width: 54
                    y: 23
                    horizontalAlignment: Text.AlignRight
                    color: "#b4b0b1"
                    text: trackRow.modelData.duration ? r.clock(trackRow.modelData.duration) : ""
                }
                Row {
                    visible: trackRow.rateMode
                    x: 274
                    y: 13
                    Repeater {
                        model: trackRow.rateMode ? 5 : 0
                        Btn {
                            required property int index
                            width: 27
                            text: "★"
                            hint: "Rate " + (index + 1)
                            property string song: trackRow.modelData.url
                            ink: (panel.ratings[song] || 0) > index ? "#ffdc98" : "#888588"
                            onClicked: panel.rate(song, panel.ratings[song] === index + 1 ? 0 : index + 1)
                        }
                    }
                }
                Rectangle {
                    x: 419
                    y: 22
                    width: 18
                    height: 18
                    radius: 9
                    visible: !panel.preview
                    color: trackRow.included ? "#f3efeb" : "transparent"
                    border.color: trackRow.included ? "transparent" : "#696668"
                    Caption {
                        visible: trackRow.included
                        anchors.centerIn: parent
                        text: "✓"
                        font.weight: 700
                        color: "#242123"
                        font.pixelSize: 12
                    }
                }
            }
            Column {
                visible: !entries.count && !panel.busy
                anchors.centerIn: parent
                width: Math.min(parent.width - 28, 310)
                spacing: 0
                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 40
                    height: 40
                    radius: 20
                    color: "#10ffffff"
                    border.width: 1
                    border.color: "#1cffffff"
                    Shape {
                        preferredRendererType: Shape.CurveRenderer
                        width: 24
                        height: 24
                        anchors.centerIn: parent
                        scale: 18 / 24
                        ShapePath {
                            strokeWidth: 1.8
                            capStyle: ShapePath.RoundCap
                            joinStyle: ShapePath.RoundJoin
                            strokeColor: "#e6ffffff"
                            fillColor: "transparent"
                            PathSvg {
                                path: panel.songs.length ? "M4 7H8M12 7H20M4 17H13M17 17H20M12 7A2 2 0 1 1 8 7A2 2 0 1 1 12 7M17 17A2 2 0 1 1 13 17A2 2 0 1 1 17 17" : "M9 17.5V6L19 4V15.5 M9 17.5A2.5 2 0 1 1 4 17.5A2.5 2 0 1 1 9 17.5 M19 15.5A2.5 2 0 1 1 14 15.5A2.5 2 0 1 1 19 15.5"
                            }
                        }
                    }
                }
                Item { width: 1; height: 10 }
                Caption {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    color: "white"
                    font.pixelSize: 15
                    font.weight: 600
                    font.letterSpacing: -.2
                    text: panel.durationError || (panel.songs.length ? "No matching songs" : "No songs in the queue")
                }
                Item { width: 1; height: 5 }
                Caption {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    elide: Text.ElideNone
                    lineHeight: 1.32
                    font.pixelSize: 13
                    color: "#99ffffff"
                    text: panel.durationError ? "Use whole minutes or m:ss (for example 2:30)." : panel.songs.length ? "Try clearing or adjusting your active filters." : "Queue local audio files first to build a smart playlist or edit tags."
                }
            }
        }
        Caption {
            visible: panel.showBottomNote
            x: 24
            y: entries.y + entries.height + 5
            width: 432
            color: "#cec9c7"
            text: panel.note
        }
        Rectangle {
            x: 24
            width: parent.width - 48
            height: 1
            y: parent.height - 70
            color: "#14ffffff"
        }
        Btn {
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 17
            x: 24
            visible: !panel.busy
            subtle: true
            ink: "#e4e0df"
            text: panel.preview ? "Back" : panel.editing ? "Playlist" : "Edit tags"
            onClicked: {
                if (panel.preview)
                    panel.preview = false;
                else
                    panel.editing = !panel.editing;
                panel.changed();
            }
        }
        Row {
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 17
            anchors.right: parent.right
            anchors.rightMargin: 21
            spacing: 8
            Btn {
                visible: panel.saved && !panel.busy
                subtle: true
                text: "Show in folder"
                onClicked: desk.reveal()
            }
            Btn {
                light: true
                text: panel.busy ? "Cancel" : panel.saved ? "Done" : !panel.editing ? "Save playlist" : panel.preview ? "Save copies" : "Review"
                enabled: panel.busy || panel.saved || (panel.editing ? panel.valid : !!panel.chosen.length)
                onClicked: if (panel.busy)
                    collection.cancel()
                else if (panel.saved)
                    panel.close()
                else if (!panel.editing)
                    panel.playlist()
                else if (!panel.preview)
                    panel.preview = true
                else {
                    panel.writing = true;
                    collection.write(panel.chosen, panel.changes, panel.cover);
                }
            }
        }
    }
}
