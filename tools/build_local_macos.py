#!/usr/bin/env python3
"""Package an Apple Silicon runtime and the game's own exported resource pack.

Use --template /path/to/templates/macos.zip for a distributable 4.7.2 release.
Without that option the installed editor runtime remains available for local QA.
Never installs an engine or replaces an unidentified build.
"""
from pathlib import Path
import argparse, hashlib, json, os, plistlib, shutil, subprocess, tempfile, zipfile

ROOT = Path(__file__).resolve().parents[1]
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--engine', default=os.environ.get('GODOT') or shutil.which('godot') or
                     '/Applications/Godot.app/Contents/MacOS/Godot')
parser.add_argument('--template', type=Path, help='Official templates/macos.zip from Godot 4.7.2 stable')
parser.add_argument("--replace", action="store_true", help="Replace only this tool's previously generated 2.0.1 local build after a successful new export")
args = parser.parse_args()
engine = Path(args.engine).resolve()
version = subprocess.check_output([engine, '--version'], text=True).strip()
if not version.startswith('4.7.2.stable.'):
    raise SystemExit(f'Expected Godot 4.7.2 stable, got {version}')
# SHA-256 of templates/macos.zip inside the official stable export_templates.tpz.
template_sha = '88df5e2e6fee99088699be66e6d42e4da4fb0c5619d054297d755a49558a4792'
if args.template and hashlib.sha256(args.template.read_bytes()).hexdigest() != template_sha:
    raise SystemExit('Incorrect macOS template. Supply templates/macos.zip from the official Godot 4.7.2 stable archive.')
destination = ROOT / 'build/quality-2.0.1'
if destination.exists():
    manifest_path = destination / 'build-manifest.json'
    previous = json.loads(manifest_path.read_text()) if manifest_path.is_file() else {}
    if not args.replace or previous.get('game_version') != '2.0.1' or previous.get('runtime_source') != str(engine):
        raise SystemExit(f'Refusing to overwrite unrecognized or unapproved build: {destination}')
destination.parent.mkdir(exist_ok=True)
staging = Path(tempfile.mkdtemp(prefix='helion-build-')) # sign outside Desktop metadata indexing

def run(argv):
    subprocess.run([str(x) for x in argv], cwd=ROOT, check=True)

try:
    app = staging / 'Helion Vanguard.app'
    macos = app / 'Contents/MacOS'
    resources = app / 'Contents/Resources'
    macos.mkdir(parents=True)
    resources.mkdir(parents=True)
    pack = resources / 'HelionVanguard.pck'
    run([engine, '--headless', '--path', ROOT, '--export-pack', 'macOS', pack])
    if not pack.exists() or pack.stat().st_size < 1000000:
        raise RuntimeError('Export did not produce a usable resource pack')
    executable = macos / 'HelionVanguard'
    universal = engine
    if args.template:
        universal = staging / 'game.universal'
        member = 'macos_template.app/Contents/MacOS/godot_macos_release.universal'
        with zipfile.ZipFile(args.template) as archive, archive.open(member) as src, universal.open('wb') as out:
            shutil.copyfileobj(src, out)
    run(['/usr/bin/lipo', universal, '-thin', 'arm64', '-output', executable])
    if args.template:
        universal.unlink()
    with (resources / 'PrivacyInfo.xcprivacy').open('wb') as f:
        plistlib.dump({'NSPrivacyTracking': False, 'NSPrivacyTrackingDomains': [],
                       'NSPrivacyCollectedDataTypes': [], 'NSPrivacyAccessedAPITypes': []}, f)
    executable.chmod(0o755)
    shutil.copyfile(ROOT / 'assets/icons/icon.icns', resources / 'icon.icns')
    info = {
        'CFBundleDevelopmentRegion': 'en', 'CFBundleExecutable': 'HelionVanguard',
        'CFBundleIdentifier': 'com.originalgames.helionvanguard',
        'CFBundleInfoDictionaryVersion': '6.0', 'CFBundleName': 'Helion Vanguard',
        'CFBundlePackageType': 'APPL', 'CFBundleIconFile': 'icon.icns',
        'CFBundleShortVersionString': '2.0.1', 'CFBundleVersion': '2.0.1',
        'LSApplicationCategoryType': 'public.app-category.games',
        'LSMinimumSystemVersion': '13.0', 'NSHighResolutionCapable': True,
        'NSSupportsAutomaticGraphicsSwitching': True,
    }
    with (app / 'Contents/Info.plist').open('wb') as f:
        plistlib.dump(info, f)
    (app / 'Contents/PkgInfo').write_bytes(b'APPL????')
    notices = staging / 'Licenses'
    notices.mkdir()
    for name in ['LICENSE', 'LICENSES.md']:
        shutil.copyfile(ROOT / name, notices / name)
    for name in ['OFL_Exo2.txt', 'OFL_Orbitron.txt']:
        shutil.copyfile(ROOT / 'assets/fonts' / name, notices / name)
    # Extract the actual compiled engine's full MIT / third-party notices.
    helper = staging / 'extract_notices.gd'
    notices_path = str(notices).replace('\\', '\\\\').replace('"', '\\"')
    helper.write_text('extends SceneTree\nfunc _initialize():\n _extract.call_deferred()\nfunc _extract():\n'
        f' var file = FileAccess.open("{notices_path}/Godot.txt", FileAccess.WRITE)\n'
        ' file.store_string(Engine.get_license_text() + "\\n\\n" + JSON.stringify(Engine.get_license_info(), "  "))\n'
        ' file.close()\n var game = root.get_node_or_null("Game")\n if game:\n  game.prepare_shutdown()\n await create_timer(0.2).timeout\n quit()\n')
    run([engine, '--headless', '--path', ROOT, '--script', helper, '--', '--defaults'])
    helper.unlink()
    shutil.copytree(notices, resources / "Licenses")
    run(['/usr/bin/xattr', '-cr', app]) # only this freshly generated bundle
    run(['/usr/bin/codesign', '--force', '--deep', '--sign', '-', app])
    run(['/usr/bin/xattr', '-cr', app])
    run(['/usr/bin/codesign', '--verify', '--deep', '--strict', app])
    manifest = {
        'game_version': '2.0.1', 'engine': version, 'architecture': 'arm64',
        'runtime_source': str(engine), 'runtime_sha256': hashlib.sha256(executable.read_bytes()).hexdigest(),
        'template_sha256': template_sha if args.template else None,
        'pack_sha256': hashlib.sha256(pack.read_bytes()).hexdigest(),
        'signing': 'local ad-hoc; strict verified in staging; no account or notarization',
        'desktop_metadata': 'FileProvider may attach FinderInfo to the app after copying; original signing verification is performed before that metadata is added',
        'packaging': 'Godot release template plus exported resource pack' if args.template else 'installed editor runtime plus exported resource pack',
    }
    (staging / 'build-manifest.json').write_text(json.dumps(manifest, indent=2) + '\n')
    (staging / 'RUN.txt').write_text('Open Helion Vanguard.app. Apple Silicon, macOS 13+.\n'
        'The app is locally signed and has not been notarized by Apple.\n'
        'Choose Explore planets for the survey or Combat for missions. F1 opens expedition controls.\n'
        'N descends or launches. H leaves the seat. Walk aft, open with F and use the ramp.\n'
        'R scans, F3 frames a photo, T tracks a glider, P saves and Tab opens the journal.\n'
        'K guides the ship to a Meridian observatory. Link the terminal with R and depart with N.\n'
        'In orbit use B to select a world and J to fly to it. X cancels and brakes.\n'
        'Combat uses W/S for thrust, the mouse to steer and its buttons for guns and missiles.\n'
        'Hangar contains all eight unlocked ships, including Peregrine and Aegis.\n')
    if destination.exists():
        shutil.rmtree(destination) # recognized build; replacement has now passed export/signing
    shutil.move(str(staging), str(destination))
    print(f'BUILD_READY {destination}', flush=True)
except BaseException:
    # Only this invocation's unique staging directory is removed on failure.
    shutil.rmtree(staging)
    raise
