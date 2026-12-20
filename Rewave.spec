import sys
from pathlib import Path
src=Path(SPECPATH)/'src'
mac_bins=[]
if sys.platform=='darwin':
    for rel, dest in (
        ('rewave-transcribe', '.'),
        ('rewave-ocr', '.'),
        ('librewave_nowplaying.dylib', '.'),
        ('bin/ffmpeg', 'bin'),
        ('bin/ffprobe', 'bin'),
    ):
        p=src/rel
        if p.is_file():
            mac_bins.append((str(p),dest))
a=Analysis([str(src/'rewave.py')],binaries=mac_bins,hiddenimports=['tools_bin','macnative','pycdlib'],datas=[(str(src.parent/'docs'/'Study-licenses.txt'),'.'),(str(src.parent/'docs'/'pycdlib-LICENSE.txt'),'pycdlib')]+[(str(src/'qml'/f),'qml') for f in ('Main.qml','StudyPanel.qml','CaptionStyle.qml','RangePanel.qml','JoinPanel.qml','ShortcutPanel.qml','PairZoom.qml','PanelSurface.qml','Segments.qml','GlassSelector.qml','glass.frag.qsb','difference.frag.qsb','tools.frag.qsb','CollectionPanel.qml','Markers.qml','Continuous.qml','Lookup.qml','Looks.qml','Sharing.qml','Capture.qml','MixPanel.qml','TrackPanel.qml','Favourites.qml','Podcasts.qml','Streams.qml','Sources.qml','CaptionExport.qml','FileInfo.qml','Loudness.qml','CueEditor.qml','MatchPanel.qml','Equalizer.qml','Btn.qml')])
# Keep QML controls, effects and shapes. Skip unrelated Qt development modules.
def needed(row):
    name=row[0]
    unused=('QtWeb','QtPdf','QtQuick3D','Qt3D','QtGraphs','QtCharts','QtDataVisualization',
            'QtLocation','QtPositioning','QtVirtualKeyboard','QtSensors','QtRemoteObjects',
            'QtQuickControls2Imagine','QtQuickControls2Material','QtQuickControls2Universal',
            '/Controls/Imagine','/Controls/Material','/Controls/Universal','/translations/',
            '/webview/','/imageformats/libqpdf','/virtualkeyboard/','QtDesigner','QtHelp')
    return not any(u in name for u in unused)
a.binaries=[r for r in a.binaries if needed(r)]
a.datas=[r for r in a.datas if needed(r)]
pyz=PYZ(a.pure)
exe=EXE(pyz,a.scripts,[],exclude_binaries=True,name='Rewave',console=False)
bundle=COLLECT(exe,a.binaries,a.datas,name='Rewave')
if sys.platform=='darwin':
    app=BUNDLE(bundle,name='Rewave.app',icon=str(src/'Rewave.icns'),bundle_identifier='org.rewave.player',
        info_plist={
            'CFBundleShortVersionString': '1.0.0',
            'CFBundleVersion': '100',
            'LSApplicationCategoryType': 'public.app-category.video',
            'NSCameraUsageDescription': 'Rewave uses the camera you select to save a silent recording on this device.',
            'NSScreenCaptureUsageDescription': 'Rewave records only the screen or window you choose.',
            'NSLocalNetworkUsageDescription': 'Rewave uses your local network only when you start Wi-Fi sharing or cast media to a DLNA TV.',
            'CFBundleDocumentTypes': [
                {
                    'CFBundleTypeName': 'Video',
                    'CFBundleTypeRole': 'Viewer',
                    'LSHandlerRank': 'Alternate',
                    'LSItemContentTypes': [
                        'public.movie',
                        'public.video',
                        'public.mpeg-4',
                        'com.apple.quicktime-movie',
                        'com.apple.m4v-video',
                        'public.avi',
                        'public.mpeg',
                        'public.mpeg-2-video',
                        'public.mpeg-2-transport-stream',
                        'org.matroska.mkv',
                        'org.webmproject.webm',
                        'com.microsoft.windows-media-wmv',
                        'com.adobe.flash.video',
                        'org.xiph.ogv',
                    ],
                    'CFBundleTypeExtensions': [
                        'mp4', 'm4v', 'mov', 'mkv', 'webm', 'avi', 'wmv', 'flv',
                        'mpg', 'mpeg', 'm2v', 'ts', 'm2ts', 'mts', 'ogv', '3gp',
                        '3g2', 'vob', 'divx', 'f4v', 'asf', 'rmvb', 'mxf',
                    ],
                },
                {
                    'CFBundleTypeName': 'Audio',
                    'CFBundleTypeRole': 'Viewer',
                    'LSHandlerRank': 'Alternate',
                    'LSItemContentTypes': [
                        'public.audio',
                        'public.mp3',
                        'public.mpeg-4-audio',
                        'com.microsoft.waveform-audio',
                        'public.aiff-audio',
                        'public.aifc-audio',
                        'public.aac-audio',
                        'org.xiph.flac',
                        'org.xiph.ogg',
                        'org.xiph.opus',
                        'org.matroska.mka',
                        'com.microsoft.windows-media-wma',
                        'com.apple.coreaudio-format',
                    ],
                    'CFBundleTypeExtensions': [
                        'mp3', 'm4a', 'aac', 'wav', 'flac', 'ogg', 'oga', 'opus',
                        'aif', 'aiff', 'aifc', 'wma', 'mka', 'caf', 'alac', 'ac3',
                        'dts', 'ape', 'wv', 'mpc', 'amr',
                    ],
                },
                {
                    'CFBundleTypeName': 'Playlist',
                    'CFBundleTypeRole': 'Viewer',
                    'LSHandlerRank': 'Alternate',
                    'LSItemContentTypes': [
                        'public.m3u-playlist',
                    ],
                    'CFBundleTypeExtensions': [
                        'm3u', 'm3u8', 'pls', 'cue',
                    ],
                },
            ],
            'UTImportedTypeDeclarations': [
                {
                    'UTTypeIdentifier': 'org.matroska.mkv',
                    'UTTypeDescription': 'Matroska Video',
                    'UTTypeConformsTo': ['public.movie'],
                    'UTTypeTagSpecification': {
                        'public.filename-extension': ['mkv', 'mk3d'],
                        'public.mime-type': 'video/x-matroska',
                    },
                },
                {
                    'UTTypeIdentifier': 'org.matroska.mka',
                    'UTTypeDescription': 'Matroska Audio',
                    'UTTypeConformsTo': ['public.audio'],
                    'UTTypeTagSpecification': {
                        'public.filename-extension': ['mka'],
                        'public.mime-type': 'audio/x-matroska',
                    },
                },
                {
                    'UTTypeIdentifier': 'org.webmproject.webm',
                    'UTTypeDescription': 'WebM Video',
                    'UTTypeConformsTo': ['public.movie'],
                    'UTTypeTagSpecification': {
                        'public.filename-extension': ['webm'],
                        'public.mime-type': 'video/webm',
                    },
                },
                {
                    'UTTypeIdentifier': 'org.xiph.flac',
                    'UTTypeDescription': 'FLAC Audio',
                    'UTTypeConformsTo': ['public.audio'],
                    'UTTypeTagSpecification': {
                        'public.filename-extension': ['flac'],
                        'public.mime-type': 'audio/flac',
                    },
                },
                {
                    'UTTypeIdentifier': 'org.xiph.ogg',
                    'UTTypeDescription': 'Ogg Audio',
                    'UTTypeConformsTo': ['public.audio'],
                    'UTTypeTagSpecification': {
                        'public.filename-extension': ['ogg', 'oga'],
                        'public.mime-type': 'audio/ogg',
                    },
                },
                {
                    'UTTypeIdentifier': 'org.xiph.ogv',
                    'UTTypeDescription': 'Ogg Video',
                    'UTTypeConformsTo': ['public.movie'],
                    'UTTypeTagSpecification': {
                        'public.filename-extension': ['ogv'],
                        'public.mime-type': 'video/ogg',
                    },
                },
                {
                    'UTTypeIdentifier': 'org.xiph.opus',
                    'UTTypeDescription': 'Opus Audio',
                    'UTTypeConformsTo': ['public.audio'],
                    'UTTypeTagSpecification': {
                        'public.filename-extension': ['opus'],
                        'public.mime-type': 'audio/opus',
                    },
                },
                {
                    'UTTypeIdentifier': 'com.adobe.flash.video',
                    'UTTypeDescription': 'Flash Video',
                    'UTTypeConformsTo': ['public.movie'],
                    'UTTypeTagSpecification': {
                        'public.filename-extension': ['flv', 'f4v'],
                        'public.mime-type': 'video/x-flv',
                    },
                },
                {
                    'UTTypeIdentifier': 'com.microsoft.windows-media-wmv',
                    'UTTypeDescription': 'Windows Media Video',
                    'UTTypeConformsTo': ['public.movie'],
                    'UTTypeTagSpecification': {
                        'public.filename-extension': ['wmv', 'asf'],
                        'public.mime-type': 'video/x-ms-wmv',
                    },
                },
                {
                    'UTTypeIdentifier': 'com.microsoft.windows-media-wma',
                    'UTTypeDescription': 'Windows Media Audio',
                    'UTTypeConformsTo': ['public.audio'],
                    'UTTypeTagSpecification': {
                        'public.filename-extension': ['wma'],
                        'public.mime-type': 'audio/x-ms-wma',
                    },
                },
            ],
        })
