# Building Helion Vanguard 2.0.2

## Run the game

Use Godot 4.7.2 stable with the Forward+ renderer. The reference build uses Apple Silicon, macOS 13 or later and the Godot Metal renderer. The game sources include exported 3D models, cooked terrain fields and the original sound bank. Playing from source does not require Blender or compilation of any native extensions.

Set `GODOT` to the executable inside your Godot installation. Run these commands in the repository root.

```sh
export GODOT="/Applications/Godot.app/Contents/MacOS/Godot"
"$GODOT" --version
python3 tools/check_content.py
"$GODOT" --headless --path . --import
"$GODOT" --path .
```

Alternatively, open `project.godot` and press **F5**. Import the project first on a clean checkout. Reading an individual script before Godot has indexed its global classes can produce misleading errors. Check the import log for script and shader errors as well as the process exit code.

Game saves and photo albums live in the custom `HelionVanguard` user data directory. On macOS this normally resolves to `~/Library/Application Support/HelionVanguard`. Automated runs should pass **`--defaults` after the double dash**. This uses a temporary in-memory profile, suppresses persistent save writes and redirects test photographs to `/tmp/helion-v2-evidence/photographs`. Use an empty, writable directory for named captures.

## Test from source

```sh
set -e
for scene in HandlingProbe PilotHandling ApproachContact LocalLandingProbe BootMotionProbe RegressionSuite ExploreMath CombatModels CombatTactics DirectorProbe EscortScreen UnifiedFlight BlockadeProbe ControllerProbe FleetGeometry TurretProbe AsteroidProbe GiantProbe AirframePhysics FlightDynamics BerthDynamics TransferTest SuitDynamics OceanProbe ReefGardenProbe WildlifeProbe WeatherPhysics
do
  "$GODOT" --headless --path . --fixed-fps 60 "tests/$scene.tscn" -- --defaults --original-score
done
"$GODOT" --headless --path . --script res://tools/HullContactBake.gd -- --defaults --verify
"$GODOT" --headless --path . --script res://tools/TerrainReliefBake.gd -- --defaults --verify
```

`HandlingProbe` exercises the free-flight controls at several tick rates. `PilotHandling` covers all eight fighter setups. `ApproachContact` checks glancing contact, inclines, shoreline rejection and wheel rollout. `LocalLandingProbe` flies a real approach, lifts off, moves to a nearby spot, cancels and resumes an overhead landing, then tests the ramp in both directions. `BootMotionProbe` checks walking, stepping, slopes and suit thrust.

Use `--warden` after the double dash in BlockadeProbe for the Vesper destroyer. The default tests the Elysian corvette. UnifiedFlight starts peaceful, toggles the encounter, checks weapons, then follows a flight down to the surface. DeploymentProbe needs a graphical window and confirms a keyboard recall back to the original orbit.

All test counts should end in `fail=0`. The source checkout can contain an optional, owner-supplied playlist. `--original-score` selects the same music path as the distributed game. The MP3s and their import settings are omitted by `git archive`. The Mac export also excludes them explicitly.

Test all three landings and return flights on a selected hull using the actual controls.

```sh
"$GODOT" --headless --path . --fixed-fps 60 tests/PlanetProbe.tscn -- \
  --defaults --original-score --preset=2 --ship=vanguard --count=3
```

## Windowed checks

Use a normal graphical session. The following tests need a real drawable and can take several minutes together, especially during first-time pipeline compilation. Let the test window keep focus.

```sh
shots="$(mktemp -d)"
for scene in MenuProbe DeploymentProbe LocalLandingProbe UnifiedFlight BlockadeProbe CabinProbe HangarProbe QualityProbe SortieProbe CampaignProbe PlanetProbe CoveProbe
do
  "$GODOT" --path . --resolution 1280x720 --audio-driver Dummy "tests/$scene.tscn" -- \
    --defaults --windowed --uncapped --original-score --preset=2 --audit \
    --shotdir="$shots/$scene" || exit 1
done
```

`QualityProbe` tests ten fleet operations and all eight fighter configurations. `SortieProbe` and `CampaignProbe` inject damage and use controlled mission conditions to cover debrief, replay and campaign transitions. `PlanetProbe` includes walking out of the airlock and returning through the ramp. `CoveProbe` covers the shore, submersion, scans, photographs and return to the pilot station. See the [production record](V2_PRODUCTION.md) for what was measured.

The independent combat bot carries its own clock. Run it without screenshots to profile flight. Adding `--shotdir` intentionally includes periodic image readback stalls.

```sh
"$GODOT" --path . --resolution 1280x720 -- --defaults --windowed \
  --mission=instant_action --autotest --uncapped --nocamcycle --seed=43117 --quitafter=85
```

## Apple Silicon app

The release builder requires Python 3, `lipo`, `codesign` and the official Godot 4.7.2 stable [export templates](https://github.com/godotengine/godot-builds/releases/tag/4.7.2-stable). Extract `templates/macos.zip` from the standard export template archive. Its expected SHA-256 is `88df5e2e6fee99088699be66e6d42e4da4fb0c5619d054297d755a49558a4792`.

```sh
python3 tools/build_local_macos.py --engine "$GODOT" --template /path/to/templates/macos.zip
APP="$PWD/build/quality-2.0.2/Helion Vanguard.app"
codesign --verify --deep --strict "$APP"
lipo -archs "$APP/Contents/MacOS/HelionVanguard"
```

Expect `arm64`. Use `--replace` only to regenerate a previous build recognized by the tool. A build without `--template` uses an installed editor executable for local testing. The distribution uses the release template. Package only `Helion Vanguard.app`. Its resources contain the engine and font notices and the project licence. The adjacent build manifest records local paths and belongs outside the archive.

Check the exported pack from an empty directory using the **editor** runtime. Launch the **release executable** separately for real play tests.

```sh
ROOT="$PWD"
QA="$(mktemp -d)"
(
  cd "$QA" || exit 1
  "$GODOT" --headless --main-pack "$APP/Contents/Resources/HelionVanguard.pck" \
    --script "$ROOT/tools/inspect_local_pack.gd" -- --defaults
)
"$APP/Contents/MacOS/HelionVanguard" --resolution 1280x720 --audio-driver Dummy -- \
  --defaults --windowed --uncapped --explore --descent --world=vesper --ship=raptor \
  --quitafter=48 --verify-descent --shotdir="$QA/vesper"
```

Every value in `[PACK]` must be true. The packaged descent must exit successfully and report `"validated":true` in its `[FLIGHT] summary`. The check covers orbital departure, heating on an atmospheric world, approach, gear deployment, settled clearance and velocity. On Selene it requires zero atmospheric heating.

## Code signing status

The app is locally ad hoc signed. It has no Developer ID signature or Apple notarization. macOS can block a downloaded copy. Check its SHA-256 against the [release](https://github.com/Bithisarea2010/Helion-Vanguard/releases/tag/v2.0.2) before opening it. The source build above is available for machines that restrict downloads. Build and verify in a local directory outside cloud sync to avoid Finder metadata affecting the strict resource envelope.

## Regenerating assets

Use [MODELING.md](MODELING.md) for the 42 generated Blender assets and the retained turret. See [WORLDS.md](WORLDS.md) for terrain baking, foliage, clouds and the five quality tiers. The earlier [1.3 build notes](https://github.com/Bithisarea2010/Helion-Vanguard/blob/1c7b8fa482d5de3fda596e8c69ca49dbb9ec4c6e/docs/BUILD.md) describe historical tools. Their fleet-wide overwrite commands can replace Planetfall hulls with older versions.
