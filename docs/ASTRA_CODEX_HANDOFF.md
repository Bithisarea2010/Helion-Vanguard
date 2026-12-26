# Astra ↔ Codex handoff ledger

This file is the compact coordination record for quality work on Helion Vanguard. It prevents two capable agents from silently overwriting each other and makes verification reproducible.

## Ownership rule

Only one agent may own a specific scene, script, shader, Blender file, imported asset, or project-setting slice at a time.

| Phase | Owner | Required handoff evidence |
| --- | --- | --- |
| Baseline and quality audit | Astra | Current branch/commit, Git status, observed strengths/weaknesses, baseline screenshots, known errors, and representative performance notes. |
| Asset or Blender creation | Astra | Source `.blend` path, exported asset path, import assumptions, source URL/license if external, and a screenshot of the asset. |
| Godot integration | Astra | Changed resource/scene/script paths, import result, scene inspection, and playtest screenshot. |
| Independent integration review | Codex | Diff review, non-overlap check, regression command/output, screenshot inspection, and license/provenance review. |
| Defect correction | Assigned explicitly | Root cause, exact files owned, fix evidence, and regression result. |
| Final release-quality gate | Codex with Astra evidence | Clean or explicitly listed console state, deterministic suite result, live combat harness evidence, performance comparison, and unresolved-risk list. |

## Handoff template

Copy this block into a task message or append it below for each substantial slice:

```text
SLICE: <short name>
OWNER: Astra | Codex
STATUS: planned | active | ready-for-review | accepted | blocked
FILES OWNED: <exact paths>
PLAYER-VISIBLE GOAL: <one sentence>
BASELINE: <screenshots / test command / performance data>
CHANGES: <concise summary>
VALIDATION: <commands, exit codes, test output, editor or runtime logs>
VISUAL EVIDENCE: <absolute screenshot paths>
ASSET PROVENANCE: <none, or source + license + intended use>
REMAINING RISKS: <specific items, or none known>
NEXT OWNER: <agent and exact next action>
```

## Baseline commands

Run from the repository root. Keep output folders separate from tracked project assets.

```sh
GODOT='/Applications/További programok Boldi/Fejlesztés/Godot.app/Contents/MacOS/Godot'

"$GODOT" --headless --path . --import
"$GODOT" --headless --path . tests/RegressionSuite.tscn
"$GODOT" --path . --resolution 1280x720 -- --mission=instant_action --autotest \
  --defaults --windowed --uncapped --nocamcycle --shotdir=/absolute/output/path --quitafter=18
```

## Review stop conditions

- Do not merge or overwrite an active owner’s files.
- Do not accept visual work without a real screenshot or runtime capture.
- Do not accept code work without a relevant import/parse/test result.
- Do not accept an external asset or plugin without license and provenance information.
- Do not mark the work complete if warnings, errors, performance regressions, broken controls, missing files, or untested visual claims remain unexplained.

## Planetfall 2.0.0

Integration starts from public main at `1c7b8fa` with the public expedition foundation
at `5ca9456`.
The initial deterministic checks passed 240 combat and 48 exploration assertions.
The original Metal round trip passed 25 assertions but showed an obstructed cabin,
an exposed compartment, a faceted orbital horizon and a spherical entry effect.

Three isolated copies separate the terrain sampler and tile renderer, the botanical
geometry and scatterer, and the Blender flight deck. The flight deck is handed over
as an exported model before its Godot import. Integration owns flight physics,
atmospheres, environments, vehicles, UI, navigation, gameplay tests and packaging.

### Handoffs

* Blender 5.2.1 exported and reimported the Tycho flight deck. The GLB has 43,147
  triangles and seven finishes. Blender checks covered 4,131 display rays, neutral
  boresight and the eight control limits. Its SHA-256 at handoff was
  `5ca5d6094f0af5fdcd7a0152a8ef1aa3784465f038f91d089faf980d1ce23179`.
  Godot 4.7.2 imported the delivered glTF after this check. Integration owns the
  cockpit and avionics from that point.
* The terrain, collider and botanical work transferred to integration after
  independent headless and windowed tests. The water material, the Pathfinder
  pressure suit and the SF-7 survey exterior are isolated follow-on tasks.
  The two Blender stages hand off files before the Godot integration stage.
* The water material transferred after isolated checks from below the waterline
  to orbit. It uses the parent’s atmospheric field and a fixed 160 × 80 sphere.
* Blender 5.2.1 reimported the 1.750 m Pathfinder pressure suit with 71,288
  triangles, 44 primitives and 26 nodes including the hand controls. Two
  original 256² normal tiles are embedded in the GLB. The exported SHA-256 was
  `d40820dbf6a7119b35a33905b3ca6a2fe4e2d4213d9b19b631b4ff6bb2e4017d`.
  Integration now owns Godot import, the controller and animation. The
  Blender artist continues separately on the cabin shell.
* The SF-7 survey exterior transferred after a Blender glTF reimport, 22,944
  exterior ray checks and 1,271 eye rays. Its 103,786 triangles share 22
  finishes. No mission ship in the combat fleet was replaced.
* The integrated pressure lock, ramp, suspension and survey relay use the
  same modelling functions and palette. Blender validated each moving
  part, baked self-occlusion and wrote three standalone GLBs before the
  Godot import and collision pass.
* The Tycho cabin passed Blender 5.2.1 round-trip checks and transferred as
  `6ffbaea06dc2a0048dddbeb02f7d43603dd4637b29a4ae496d430baf86cd0aa5`.
  It has eight mesh nodes, 37 surfaces and 155,540 triangles. Godot imported
  it with the four detail normals before integration added independent cabin
  lighting, three live instruments, physical containment and access to EVA.
  The windowed CabinProbe completed 24 checks including tether recovery
  and reseating. LensProbe completed 22 checks including the saved frame,
  with suit meshes removed from the light index while changing cabin layers.
* The forest pass adds the original bark relief map and leaf sprays, tree
  winding and graded distant crowns. The high quality foliage tiers extend
  the tree line to the far side of the water.
* The Meridian handoff includes the Blender generator and a 164,020-triangle
  GLB with six meshes and 33 material surfaces. Its SHA-256 is
  `5b933de5e74ae88d316b78b117f5637301a8963ac4095b40f64c0b9dafd0b4fa`.
  Blender reimport cleared 112 pairs of rotor angles, 1,599 deck rays and
  1,365 arrival rays. Godot integrates the pad, approach and terminal.
* Seven modular survey airframes share a cabin cell. Each pair of pressure
  lock doors clears its own hull. The artist corrected a shield intersection
  on the Paladin before the 336 cockpit rays and gear checks passed.
  The integrated ship contact skins are built by `tools/HullContactBake.gd`.
* The subsequent combat handoff replaces the eight fighter exteriors with
  cockpit shells, seated pilots and hardpoints from `blender_src/combat_fleet.py`.
  The original weapon coordinates and bounds are preserved. Blender reimport
  confirmed 504 cockpit rays, 33 muzzle locations and 21 exhaust axes.
  Runtime nozzle widths and axial positions use each model’s measured outlets.

### Release integration

The final integration combines the terrain and plant streamers, cockpit, pressure suit,
survey ships and combat fleet. It adds a walkable cabin and ramp, thermal flight model,
airless approaches, interplanetary transfers, diving, docking, atmospheric weather,
a live combat scope, mission events and a flight recorder. The game and the package
both report version 2.0.0. See the [production record](V2_PRODUCTION.md) for the
separate headless, rendered and packaged tests and their limits.

### Unified flight 2.0.1

Three isolated implementation branches delivered the fleet and cockpit finishes,
planetary light and terrain, atmospheric patrols, operations scenery and escort AI.
Integration added the shared enemy preference, live weapons, blockade encounters,
deployment and recall, controls, HUD and migration checks. Review caught a
material lifetime defect on cockpit teardown, missing input focus on recall,
a stale trail after origin shifts and final debris that stopped too early.
The updated [production record](V2_PRODUCTION.md) lists the reruns and limits.

### Flight handling 2.0.2

Three isolated implementation branches covered mission fighters and camera motion,
contact dynamics and astronaut movement. Integration added the free-flight controller,
local approach, terrain checks, overhead view and instrumentation. Combined tests
caught a hover controller fighting the gear on slopes and a wing striking a tree
above an otherwise level patch. The final [results](V2_PRODUCTION.md) include the
integrated handling measurements and the installed release flight.
