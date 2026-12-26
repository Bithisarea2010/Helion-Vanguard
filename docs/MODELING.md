# Rebuilding Helion Vanguard models

The game uses the checked-in GLBs. Contributors changing geometry should work
from the repository root in a clean checkout with **Blender 5.2.1 LTS** and
**Godot 4.7.2**. The generators use Blender’s bundled Python, NumPy and glTF
exporter. They reset the scene and normally overwrite their own outputs. Close
the Godot editor during a batch rebuild and inspect `git status --short` first.

## Start with one model

Set `BLENDER` and `GODOT` to executable paths if the commands are outside your
shell’s search path. This shell function starts an isolated Blender process per
model. It passes everything after the generator name to that script.

```sh
BLENDER="${BLENDER:-blender}"
GODOT="${GODOT:-godot}"
review="$(mktemp -d "${TMPDIR:-/tmp}/helion-models.XXXXXXXX")"

rebuild_helion_model() (
    generator=$1
    shift
    "$BLENDER" --background --factory-startup --threads 2 --python-exit-code 1 \
        --python "blender_src/${generator}.py" -- "$@"
)

rebuild_helion_model combat_fleet --ships vanguard --check-only \
    --preview "$review/vanguard" --views bow pilot chase
```

The example checks fit and renders three views without replacing the fighter.
Run `rebuild_helion_model combat_fleet --ships vanguard` to bake occlusion and
write the final GLB. A preview flag by itself still permits export.

## Build order and outputs

This full pass regenerates **42 GLBs**. Run individual commands instead when
their inputs are already current. The relay generator also replaces
`blender_src/blends/helion_relay.blend`.

```sh
(
    set -e
    for generator in pathfinder_suit combat_pilot combat_fleet battle_foundry \
        flightdeck_v2 tycho_cabin vanguard_survey survey_fleet expedition_fittings \
        survey_crew meridian_observatory orbital_hangar relay_foundry reef_fauna echo_array
    do
        rebuild_helion_model "$generator"
    done
)
```

Output paths below are relative to `assets/models/`. Each stem ends in `.glb`.

| Generator in `blender_src/` | Outputs | Dependencies and fitting details |
| --- | --- | --- |
| `pathfinder_suit.py` | `explore/pathfinder_suit` | Walking EVA rig with 26 transforms. Keep joint names, parents and axes aligned with `PathfinderMotion.gd`. |
| `combat_pilot.py` → `combat_fleet.py` | `combat/combat_pilot`, eight `combat/<id>` hulls | The pilot reads the walking suit and uses the grip tools in `survey_pilot.py`. Each fighter checks this separate insert against its canopy. Preserve `CombatMk2*` names, `CombatCrew.VISORS`, collision bounds and `ShipDB.gd` weapon and engine positions. |
| `battle_foundry.py` | Four `enemy_*`, six `capital_*`, `base_bastion` | Imports the other `battle_*.py` modules. Keep `battle_contracts.json`, `MOUNT_*` sockets and `SUB_*` pivots synchronized with gameplay. |
| `flightdeck_v2.py`, `tycho_cabin.py` | `flightdeck_v2`, `explore/tycho_cabin` | The deck origin is the pilot’s eye. The cabin preview inserts it at `(0, 0.485, -3.8)`. Keep each live screen separate with its original UVs. |
| `vanguard_survey.py` → `survey_fleet.py` | `explore/vanguard_survey`, `explore/survey_cell`, seven other `explore/<id>_survey` kits | Vanguard includes its own pressure shell. The other seven kits share the cell as an identity-transform sibling. The kit generator imports the SF-7 Python source. |
| `expedition_fittings.py` | `explore/pressure_lock`, `explore/landing_gear`, `explore/survey_relay` | One run replaces all three articulated assemblies. |
| `survey_crew.py` | `explore/survey_pilot` | Requires the cabin, cell and all eight survey hulls. Builds a temporary lightweight suit, calls the seating tools and checks all 392 sightlines before replacing only the seated pilot. |
| `meridian_observatory.py`, `orbital_hangar.py`, `relay_foundry.py` | `explore/meridian_observatory`, `explore/meridian_hangar`, `helion_relay` | Keep the local pivots for the habitat, arrays, dish, hangar equipment and gate rotor. |
| `reef_fauna.py`, `echo_array.py` | `explore/reef/moonveil`, `explore/reef/sunfin`, `explore/reef/echo_array` | Each animal uses one surface. Preserve the skin atlas, vertex colors and UV2 deformation weights. |

Use metres, +Y up and −Z forward in Godot. Preserve the shader inputs in
`COLOR_0`, material names and UV channels. The Python sources define the geometry.
To refresh an editable scene, pass `--blend blender_src/<generator>.blend` to
`flightdeck_v2`, `tycho_cabin`, `pathfinder_suit` or `vanguard_survey` during export.

## Avoid unintended replacements

- Run `rebuild_helion_model survey_fleet --kits-only --ships wasp` to replace
  just one kit. Omitting `--kits-only` also rebuilds the shared cell. Use
  `--cell-only` to change only the cell.
- Run `rebuild_helion_model survey_crew --check-only` to test the seat.
  Running `survey_pilot.py` alone substitutes the walking suit and rewrites the pilot.
  Inspect the checked-in seat with `rebuild_helion_model survey_pilot --reimport`.
- Use `--check-only` for the two fighter generators, the deck, cabin, both
  survey hull generators, the seated and walking suits, the observatory and
  reef fauna. Reserve `--quick` for checks. The SF-7 skips its occlusion bake
  in quick mode. The fittings, hangar, gate and hydrophone always export.
- Battle ships use `--check` and `--review`. For example, run
  `rebuild_helion_model battle_foundry --check --ships kraken razor --review "$review/battle"`.
- The older `shipgen.py` recipes, `hero_fleet.py`, `fleet_v2.py` and
  `detail_pass.py` predate these assets. **Never copy their output with a
  wildcard into `assets/models/`.** Eleven enemy, capital and base filenames
  overlap the current battle fleet. The earlier `ship_*.glb`, `cockpit.glb`,
  `asteroid_*.glb` and `explore/survey_suit.glb` are historical models.
  `tools/AsteroidBake.gd` now builds the belt relief resource.

The game still uses the separate articulated `turret.glb`. Keep that file for
routine builds. To inspect a regenerated candidate, target the original input
and a fresh directory. The old pass falls back to live models if its source
directory is missing, catches individual failures and uses a process-dependent
hash seed. Check the log and the yoke and barrel pivots before replacing it.

```sh
test -s assets/models_original/turret.glb &&
    rebuild_helion_model detail_pass "$review/turret" turret --src="$PWD/assets/models_original" &&
    test -s "$review/turret/turret.glb"
```

## Import and verify

Import after Blender finishes. When a survey exterior changes, regenerate
`assets/collision/*_skin.res` by running the contact command once without
`--verify`, then repeat with `--verify`. Run the checks relevant to the edit.

```sh
"$GODOT" --headless --path . --import
"$GODOT" --headless --path . --script res://tools/HullContactBake.gd -- --defaults --verify
"$GODOT" --headless --path . tests/AirframePhysics.tscn -- --defaults
"$GODOT" --headless --path . tests/CombatModels.tscn -- --defaults
"$GODOT" --headless --path . tests/FleetGeometry.tscn -- --defaults
"$GODOT" --headless --path . tests/WildlifeProbe.tscn -- --defaults
"$GODOT" --path . --resolution 1280x720 tests/HangarProbe.tscn -- \
    --defaults --windowed --all --shotdir="$review/hangar"
```

Review the five hangar angles for each fighter and survey hull. Check visible
changes in the relevant gameplay scene too. Inspect generated PNGs and
`.import` files, keep `.godot/` out of source control and update the
[asset manifest](../assets/manifest.json) and [credits](../LICENSES.md)
when sources, file hashes or attribution change.
