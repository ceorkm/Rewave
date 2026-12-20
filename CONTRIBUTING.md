# Contributing to Rewave

Contributions, bug reports, and UI polish improvements are welcome.

## Development Setup

```bash
python3 -m venv .venv
source .venv/bin/activate
pip install -r requirements.txt
python3 src/rewave.py
```

Ensure `ffmpeg` and `ffprobe` are installed on your `PATH` (or run `./scripts/fetch-ffmpeg.sh` on macOS Apple Silicon to place static binaries in `src/bin/`).

## Guidelines

1. **Keep edits non-destructive:** Source media files must never be modified in place. Write exports atomically to temporary files, verify them, and rename into `~/Downloads/Rewave/`.
2. **Zero UI warnings:** QML changes should produce zero Qt/QML warnings (`ReferenceError`, `TypeError`, binding loops) across both `1160×680` and `760×480` window sizes.
3. **No committed binaries:** Keep `Rewave.app/`, `Rewave.dmg`, `src/bin/`, and compiled Swift helpers untracked (see `.gitignore`).

## License

By contributing, you agree that your contributions will be licensed under the [GNU General Public License v3.0 or later](LICENSE).
