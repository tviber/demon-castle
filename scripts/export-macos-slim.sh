#!/usr/bin/env bash
# One-shot custom Godot 4.7.2 macOS export. Does not modify the checkout or global templates.
set -euo pipefail
help() {
    printf '%s\n' 'Usage: export-macos-slim.sh [--apple-silicon] [repository root] [output.zip]' \
      'Set GODOT to your Godot 4.7.2 executable; stock macos.zip defaults to the installed export template.' \
      'Overrides: STOCK_MACOS_TEMPLATE=/path/macos.zip; SLIM_MACOS_RELEASE=/path/v0.0.3-macos-universal.tar.xz.' \
      'Linux supports export/structure checks only. On macOS, this script also verifies the app and starts it.'
}
arch=universal
if [[ "${1:-}" == '--apple-silicon' ]]; then arch=arm64; shift; fi
if [[ $# -gt 2 || "$*" == '--help' || "$*" == '-h' ]]; then help; exit 0; fi
root=$PWD
if [[ $# -ge 1 ]]; then root=$(cd "$1" && pwd); fi
dest="$root/dist/macos/BloodSummonHD.zip"
if [[ "$arch" == arm64 ]]; then dest="$root/dist/macos/BloodSummonHD-arm64.zip"; fi
if [[ $# -ge 2 ]]; then dest=$2; fi
case "$dest" in /*.zip) ;; *.zip) dest="$PWD/$dest";; *) help >&2; exit 2;; esac
game=godot
if [[ -n "${GODOT:-}" ]]; then game=$GODOT; fi
game=$(command -v "$game") || { echo 'Set GODOT to the 4.7.2 Godot editor executable.' >&2; exit 2; }
case "$game" in /*) ;; *) game="$PWD/$game";; esac
version=$("$game" --version)
case "$version" in 4.7.2.stable.official.*) ;; *) echo "Official Godot 4.7.2 required; found $version" >&2; exit 2;; esac
for tool in python3 shasum curl unzip tar; do command -v "$tool" >/dev/null || { echo "Missing $tool" >&2; exit 2; }; done
[[ -f "$root/godot/project.godot" && -f "$root/scripts/pack_webp.gd" ]]
stock=
if [[ -n "${STOCK_MACOS_TEMPLATE:-}" ]]; then
    stock=$STOCK_MACOS_TEMPLATE
elif [[ $(uname -s) == Darwin ]]; then
    stock="$HOME/Library/Application Support/Godot/export_templates/4.7.2.stable/macos.zip"
else
    local_share="$HOME/.local/share"
    if [[ -n "${XDG_DATA_HOME:-}" ]]; then local_share=$XDG_DATA_HOME; fi
    stock="$local_share/godot/export_templates/4.7.2.stable/macos.zip"
fi
[[ -f "$stock" ]] || { echo "Install the official 4.7.2 export templates in Godot (Editor → Manage Export Templates), or set STOCK_MACOS_TEMPLATE." >&2; exit 2; }
# Guard both symlink aliases and existing hard links before writing any output.
if ! python3 - "$stock" "$dest" <<'PYGUARD'
from pathlib import Path
import sys

stock, dest = map(Path, sys.argv[1:])
if dest.resolve() == stock.resolve() or (dest.exists() and dest.samefile(stock)):
    raise SystemExit("Output ZIP must not replace the stock macOS export template.")
PYGUARD
then
    exit 2
fi
sha256() { shasum -a 256 -- "$1" | awk '{print $1}'; }
[[ $(sha256 "$stock") == 88df5e2e6fee99088699be66e6d42e4da4fb0c5619d054297d755a49558a4792 ]] \
    || { echo 'Official macos.zip SHA256 mismatch; aborting.' >&2; exit 1; }
tmp=$(mktemp -d /tmp/dc-macos-slim.XXXXXXXX)
trap 'rm -rf -- "$tmp"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
mkdir "$tmp/temp"
export TMPDIR="$tmp/temp" TEMP="$tmp/temp" TMP="$tmp/temp"
release="$tmp/runtime.tar.xz"
if [[ -n "${SLIM_MACOS_RELEASE:-}" ]]; then
    release=$SLIM_MACOS_RELEASE
else
    curl -fLsS --retry 3 https://github.com/tviber/demon-castle/releases/download/v0.0.3/BloodSummonHD-v0.0.3-macos-universal.tar.xz -o "$release"
fi
[[ $(sha256 "$release") == 1948c3f95978af5212593654b6c1c8c2609da57e6aefabeb5beb20cd84ed8dbd ]] \
    || { echo 'Pinned slim release SHA256 mismatch; aborting.' >&2; exit 1; }
mkdir -p "$tmp/project"
tar -C "$root/godot" --exclude=.godot --exclude=.release-stage --exclude=build -cf - . | tar -xf - -C "$tmp/project"
python3 - "$stock" "$release" "$tmp" "$arch" <<'PY'
from copy import copy
import hashlib
from pathlib import Path
import re
import struct
import sys
import tarfile
from zipfile import ZipFile

stock, release, tmp = map(Path, sys.argv[1:4])
with tarfile.open(release) as source:
    binary, = (m for m in source.getmembers() if m.isfile() and '.app/Contents/MacOS/' in m.name)
    runtime = source.extractfile(binary).read()
if hashlib.sha256(runtime).hexdigest() != '591b75ceb02a0d0cbd1ce17a5e57274864bbec996449fd3b1253a7caab57a37e':
    raise SystemExit('Pinned universal runtime SHA256 mismatch')
magic, count = struct.unpack_from('>II', runtime)
if (magic, count) != (0xCAFEBABE, 2) or {struct.unpack_from('>I', runtime, 8 + i * 20)[0] for i in range(count)} != {0x1000007, 0x100000C}:
    raise SystemExit('Expected universal x86_64 + arm64 runtime')
target = 'macos_template.app/Contents/MacOS/godot_macos_release.universal'
if sys.argv[4] == 'arm64':
    arm, = (row for row in (struct.unpack_from('>IIIII', runtime, 8 + i * 20) for i in range(count))
            if row[0] == 0x100000C)
    _, _, offset, size, _ = arm
    runtime = runtime[offset:offset+size]
    if struct.unpack_from('<II', runtime) != (0xFEEDFACF, 0x100000C):
        raise SystemExit('Invalid arm64 slice in pinned universal runtime')
template = tmp / 'macos-slim.zip'
with ZipFile(stock) as src, ZipFile(template, 'x') as dst:
    if src.namelist().count(target) != 1:
        raise SystemExit('Official template is missing expected runtime slot')
    arm_slot = target.removesuffix('.universal') + '.arm64'
    for entry in src.infolist():
        if sys.argv[4] == 'arm64':
            if entry.filename == arm_slot:
                continue
            if entry.filename == target:
                arm_entry = copy(entry)
                arm_entry.filename = arm_slot
                dst.writestr(arm_entry, runtime)
                continue
        dst.writestr(entry, runtime if entry.filename == target else src.read(entry))
cfg = tmp / 'project' / 'export_presets.cfg'
text = cfg.read_text()
match, = re.finditer(r'(?m)^\[preset\.(\d+)\]\n\s*name="macOS"\nplatform="macOS"$', text)
options = re.search(rf'(?ms)^\[preset\.{match[1]}\.options\]\n.*?(?=^\[|\Z)', text)
if not options:
    raise SystemExit('macOS export options missing')
data = options[0]
if 'binary_format/architecture="universal"' not in data or 'codesign/codesign=1' not in data:
    raise SystemExit('Expected universal, ad-hoc macOS preset')
data, count = re.subn(r'(?m)^custom_template/release=""$', f'custom_template/release="{template}"', data)
if count != 1:
    raise SystemExit('Expected a preset with no existing custom release template')
data = data.replace('binary_format/architecture="universal"', f'binary_format/architecture="{sys.argv[4]}"')
cfg.write_text(text[:options.start()] + data + text[options.end():])
PY
export XDG_DATA_HOME="$tmp/xdg-data" XDG_CACHE_HOME="$tmp/xdg-cache" XDG_CONFIG_HOME="$tmp/xdg-config"
run() {
    local log=$1
    shift
    if ! "$game" --headless --path "$tmp/project" "$@" >"$tmp/$log" 2>&1; then
        tail -80 "$tmp/$log" >&2
        return 1
    fi
}
if [[ $(uname -s) == Darwin ]]; then
    export HOME="$tmp/user"
    mkdir -p "$HOME"
fi
run import.log --import
# The theme can be scanned before the font cache is populated on a fresh Godot import.
if grep -Eq '^(SCRIPT )?ERROR:' "$tmp/import.log"; then
    run import.log --import
    if grep -E '^(SCRIPT )?ERROR:' "$tmp/import.log"; then exit 1; fi
fi
touch "$tmp/project/.release-stage"
run textures.log --script "$root/scripts/pack_webp.gd"
grep -F 'RELEASE_TEXTURES ' "$tmp/textures.log"
# Use an explicit bundle path: Godot's ZIP exporter uses a temporary name
# shared by other running exporters of the same game.
title=$(sed -n 's/^config\/name="\([^"]*\)"$/\1/p' "$tmp/project/project.godot")
case "$title" in ''|*/*|*$'\n'*) echo 'Invalid project application name.' >&2; exit 1;; esac
mkdir "$tmp/app"
apps="$tmp/app/$title.app"
run export.log --export-release macOS "$apps"
if grep -E '^(SCRIPT )?ERROR:' "$tmp/export.log"; then exit 1; fi
[[ -d "$apps" ]]
binaries=("$apps/Contents/MacOS/"*)
[[ "${#binaries[@]}" == 1 && -x "$binaries" ]]
python3 - "$binaries" "$arch" <<'PY'
from pathlib import Path
import struct, sys
f = Path(sys.argv[1])
data = f.read_bytes()
if sys.argv[2] == 'universal':
    assert struct.unpack_from('>II', data) == (0xCAFEBABE, 2), 'Not a two-slice Mach-O'
    slices = [struct.unpack_from('>IIIII', data, 8 + i*20) for i in range(2)]
    assert {s[0] for s in slices} == {0x1000007, 0x100000C}, 'Architecture mismatch'
else:
    assert struct.unpack_from('<II', data) == (0xFEEDFACF, 0x100000C), 'Not a thin arm64 Mach-O'
    slices = [(0x100000C, 0, 0, len(data), 0)]
for cpu, _, offset, size, _ in slices:
    assert size > 0 and offset + size <= len(data)
    header = struct.unpack_from('<8I', data, offset)
    assert header[:2] == (0xFEEDFACF, cpu)
    cmdpos = offset + 32
    signature = False
    for _ in range(header[4]):
        cmd, n = struct.unpack_from('<2I', data, cmdpos)
        assert n >= 8 and cmdpos + n <= offset + size
        if cmd == 0x1D:  # LC_CODE_SIGNATURE
            pointer, nbytes = struct.unpack_from('<2I', data, cmdpos + 8)
            assert nbytes > 0 and pointer + nbytes <= size
            assert struct.unpack_from('>I', data, offset + pointer)[0] == 0xFADE0CC0
            signature = True
        cmdpos += n
    assert signature, 'Missing embedded signature'
print(f'Mach-O {sys.argv[2]}, {len(data):,} bytes; each slice has an embedded signature.')
PY
if [[ $(uname -s) == Darwin ]]; then
    slices=$(xcrun lipo -archs "$binaries")
    case "$arch:$slices" in
        'arm64:arm64'|'universal:arm64 x86_64'|'universal:x86_64 arm64') ;;
        *) echo "Unexpected native architectures: $slices" >&2; exit 1 ;;
    esac
    if [[ "$arch" == arm64 && $(uname -m) != arm64 ]]; then
        echo 'Apple Silicon release requires native boot verification on an Apple Silicon Mac.' >&2
        exit 1
    fi
    codesign --verify --deep --strict --all-architectures "$apps"
    python3 - "$binaries" "$tmp/boot.log" <<'PY'
from pathlib import Path
import subprocess, sys
binary, log = sys.argv[1:]
# HOME points at the temporary profile; this only loads the title.
run = subprocess.run([binary, '--headless', '--verbose', '--log-file', log, '--quit-after', '90'], timeout=90)
lines = Path(log).read_text(errors='replace').splitlines()
errors = [s for s in lines if s.startswith(('SCRIPT ERROR:', 'ERROR:')) and s != 'ERROR: 2 resources still in use at exit.']
if run.returncode or errors or not any("Completed load for: 'res://assets/ui/key-art.webp'" in s for s in lines):
    print('\n'.join(lines[-80:]), file=sys.stderr)
    raise SystemExit('Native game startup failed.')
PY
else
    echo 'Cross-export only: verify Gatekeeper/signing and native startup on macOS.'
fi
python3 - "$apps" "$tmp/BloodSummonHD.zip" <<'PY'
from pathlib import Path
import sys
from zipfile import ZIP_DEFLATED, ZipFile
app, output = map(Path, sys.argv[1:])
packs = list((app / 'Contents/Resources').glob('*.pck*'))
if len(packs) != 1 or packs[0].suffix != '.pck':
    raise SystemExit('Unexpected duplicate or missing PCK')
with ZipFile(output, 'x', compression=ZIP_DEFLATED, compresslevel=6) as zip:
    for f in sorted(app.rglob('*')):
        if f.is_symlink():
            raise SystemExit('Unexpected symlink in app bundle')
        if f.is_file():
            zip.write(f, f.relative_to(app.parent))
PY
unzip -tq "$tmp/BloodSummonHD.zip"
mkdir -p "$(dirname "$dest")"
stage="$dest.slim-$$.tmp"
cp "$tmp/BloodSummonHD.zip" "$stage"
mv -f "$stage" "$dest"
printf 'ZIP bytes: %s\n' "$(wc -c <"$dest" | tr -d ' ')"
shasum -a 256 -- "$dest"
echo 'The app is ad-hoc signed, not Apple notarized. Installing the Godot editor on the target Mac is not required.'

