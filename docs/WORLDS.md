# Explore planets

## Fly a survey

Open **Fly** and choose a destination and spacecraft. For an uninterrupted survey, set **Enemies** to **Off**. Press **Y** during flight to change the setting. **Begin descent** lands under guidance. **Enter orbit** starts in free flight. **Local time** sets the light. The **Camera** menu controls introductions independently of the Cinema graphics preset.

| World | Radius | Surface gravity | Atmosphere height | Arrival altitude | Survey site |
| --- | ---: | ---: | ---: | ---: | --- |
| Elysian | 60 km | 9.81 m/s² | 9 km | 15.5 km | Conifer forest and a fjord leading to Linnet Cove |
| Vesper | 46.5 km | 7.41 m/s² | 7.3 km | 15.5 km | Salt flats, iron mesas, succulents and brine |
| Selene | 12 km | 1.62 m/s² | Airless | 8.2 km | Crater rim, ejecta and basalt fragments |

### Landing away from a survey site

Start the guided descent with **N**. Press **X** to take control while you still have room to slow down. For a small relocation after landing, hold **Space** to lift off and leave the gear down. Below 225 m in manual flight, use **G** if needed to extend the gear. Press **C** twice from chase view to look down. Use **comma / period** to slide and **W / S** to adjust your fore and aft position. Slow to 18 m/s or less and press **N** over clear, level ground. The approach can stop if obstacles appear under a wing. Move to a clearing and try again. With the gear up, **N** returns to the survey site.

These [survey](../scripts/explore/SurveyMission.gd) steps use the default keys. **F1** shows your current bindings.

1. Press **N** in orbit to land or **X** to cancel guidance and brake. After touchdown press **H**, back up with **S**, press **F** near the airlock and wait for the ramp.
2. Walk outside and press **R** to scan. Scan again within 12 m of the relay. Take a surface photo with **P**. On foot, **B** changes your destination between the relay, the ramp and, on Elysian, the cove.
3. Press **F** by the ramp to board and again at the pilot seat. Launch with **N** to return the survey to orbit. **Tab** opens the journal.
4. In orbit, select a destination with **B** and transfer with **J**. **K** requests docking or departure at Meridian. Depart before transferring.

### Linnet Cove

Choose **Elysian → Field study → Linnet Cove / Dive**, or select the cove with **B** after landing. Follow the markers around the port wing. Swim toward **Echo-7** on the bed about 12 m down. Hold **Ctrl** to dive, release to hold depth and press **R** while submerged within 7 m of the instrument. **L** toggles the lamp.

To complete the study, stay near Echo-7 and press **T** to follow the Moonveil ray, **P** to photograph it, then **T** and **P** for a Sunfin. Press **T** to return to the diver and **Space** to surface. The [journal](../scripts/explore/ExplorationJournal.gd) saves progress to `user://exploration_v2.json` and indexes photos in `user://expedition_photos/`.

## Set quality before launching

Start with **Settings → Video → Quality preset → High** and **85% 3D render scale**, the defaults. Restart the expedition after switching tiers to refresh terrain and wildlife settings.

| Preset | Cells per terrain patch edge | Near tree detail | Active cloud samples¹ | Sun shadow reach | Sunfin count |
| --- | ---: | ---: | ---: | ---: | ---: |
| 0 Low | 20 | 21 m | 5 | Off | 10 |
| 1 Medium | 28 | 29 m | 8 | 90 m | 16 |
| 2 High | 32 | 39 m | 13 | 155 m | 24 |
| 3 Ultra | 36 | 46 m | 20 | 240 m | 36 |
| 4 Cinema | 44 | 49 m | 36 | 396 m | 48 |

¹ Near the active world. The cloud shader adjusts for distance and stops early in opaque clouds.

- If the GPU limits frame rate, lower **3D render scale**. At 85%, the 3D image contains 72% as many pixels as the output. The interface stays at full resolution. Above 100% it supersamples. High adds ambient occlusion and light shafts. Cinema uses an 8192-pixel shadow atlas, four sun cascades, screen-space indirect lighting and reflections, and finer water tracing.
- If CPU time or memory is tight, lower the **quality preset**. This reduces patch resolution, plant detail and wildlife counts. Compare tile uploads during approach with frame times in a settled view.

## How the worlds fit together

[ExploreWorld](../scripts/explore/ExploreWorld.gd) keeps three [bodies](../scripts/explore/ExpeditionBody.gd) in one scene. [OriginFrame](../scripts/explore/OriginFrame.gd) shifts local roots at 512 m and tracks a 64-bit origin. [PlanetDefinition](../scripts/explore/PlanetDefinition.gd) supplies defaults, inverse-square gravity and air density. [World resources](../data/explore/) override them. Elysian inherits the defaults. The [flight model](../scripts/explore/AtmosphericFlightModel.gd) uses wind-relative speed for drag, lift and entry heating.

### Terrain and plants

[PlanetSampler](../scripts/explore/PlanetSampler.gd) uses the same seeded surface for terrain, flight, walking and vegetation. [TerrainStreamer](../scripts/explore/TerrainStreamer.gd) refines a cube-sphere quadtree by clearance and distance. Each body schedules up to two [patch jobs](../scripts/explore/TerrainPatch.gd). The main thread uploads meshes, retains parents until all four children are ready and maintains up to 16 terrain colliders below 125 m clearance.

[VegetationStreamer](../scripts/explore/VegetationStreamer.gd) batches seeded instances by species with `MultiMesh` in 10 m ground-cover cells, 80 m forest or rock cells and 320 m distant groves. Ground cover streams below 70 m. [ForestContacts](../scripts/explore/ForestContacts.gd) reuses colliders for trunks, rocks, woody stems and fallen logs. [CinemaPlants](../scripts/explore/CinemaPlants.gd) adds fine geometry for 14 growth types in two age classes across Elysian and Vesper. Selene uses geology only.

### Air, water and wildlife

[ExpeditionLighting](../scripts/explore/ExpeditionLighting.gd) shares a sun direction across sky, terrain, water and clouds. In [the shaders](../shaders/explore/), `air_column.gdshaderinc` shades the sky and distant bodies, `limb.gdshader` draws the atmospheric rim and `suspension.gdshader` handles local haze. [CloudField](../scripts/explore/CloudField.gd) and `clouds.gdshader` sample the same 96³ volume. **V** advances [weather](../scripts/explore/WeatherSystem.gd) on Elysian and Vesper.

[OceanDynamics](../scripts/explore/OceanDynamics.gd) and `ocean_motion.gdshaderinc` share waves, footsteps and downwash. [Water shading](../shaders/explore/water.gdshader) uses the terrain depth field for shoreline foam, refraction and underwater light. [SuitBuoyancy](../scripts/explore/SuitBuoyancy.gd) models displacement, trim and pressure. Follow Elysian’s [coastal gliders](../scripts/explore/CoastalWildlife.gd) with **T** in fair daylight.

[ReefGarden](../scripts/explore/ReefGarden.gd) prepares kelp, brain coral, anemones, sponges and grass within 158 m and displays them within 113 m. [ReefHabitats](../scripts/explore/ReefHabitats.gd) reserves the approach and swimming routes for [ReefEncounter](../scripts/explore/ReefEncounter.gd). Echo-7 lies 14 m to port and 184 m along the inlet in `PlanetSampler.survey_frame()`.

## Reproduce a flight or a fixed view

Use the imported project root, Godot 4.7.2 Forward+ and one visible window. Set `GODOT` to the executable. `--defaults` isolates settings and progress. The [flight recorder](../scripts/explore/FlightRecorder.gd) prints `[EXPLORE_BENCH]` and a final `[FLIGHT]` summary without screenshot readback.

```sh
"$GODOT" --path . -- --defaults --windowed --uncapped --explore --descent \
  --world=elysian --ship=vanguard --day=0.035 --weather=1 --cinematics=2 \
  --preset=2 --renderscale=0.85 --quitafter=100 --verify-descent
```

Other worlds are `vesper` and `selene`. Day is a rotation fraction, with `0.035` at sunrise and `0.25` at midday. Weather indices follow `WeatherSystem.NAMES`, from Clear (`0`) to Sandstorm (`9`). The world resources set the seeds. Frame timing and worker completion order can vary.

[ExpeditionViews](../tests/ExpeditionViews.gd) accepts `--scale`. Each `[VIEW]` record covers 120 frames before PNG capture. Compare p95 frame time, draw calls and triangles under matching conditions. Discard samples with hidden frames.

```sh
shots="$(mktemp -d)"
printf '%s\n' "$shots"
"$GODOT" --path . tests/ExpeditionViews.tscn -- --defaults --windowed --uncapped \
  --world=elysian --surface --preset=4 --scale=0.85 --render-bench --shotdir="$shots"
```

For a [full dive](../tests/CoveProbe.gd), replace `tests/ExpeditionViews.tscn` with `tests/CoveProbe.tscn` and remove `--world=elysian`, `--surface` and `--render-bench`. It tests photography only in a window. With `--defaults`, shutter photos go to `/tmp/helion-v2-evidence/photographs`.

### Headless checks

```sh
(
  set -e
  "$GODOT" --headless --path . --script res://tools/TerrainReliefBake.gd -- --defaults --verify
  for probe in ExploreMath TerrainProbe VegetationProbe CinemaProbe WeatherPhysics OceanProbe \
               SuitDynamics ReefGardenProbe WildlifeProbe TransferTest
  do
    "$GODOT" --headless --path . "tests/$probe.tscn" -- --defaults
  done
)
```

## Rebuild only changed assets

The generated files ship with the project. Rebuilds overwrite their outputs. Reimport changed images and models before testing.

| Source | Output |
| --- | --- |
| [TerrainReliefBake.gd](../tools/TerrainReliefBake.gd) | Omit `--verify` above to regenerate height and basin fields, including Selene’s regolith. Append `res://data/explore/elysian.tres` to target one world. Update the matching sampler revision after changing elevation math. A mismatched signature disables cached relief. |
| [bake_foliage.py](../tools/bake_foliage.py) with Python 3 and Pillow | Leaf sprays, meadow sprays and bark relief |
| [cloud_field.py](../tools/cloud_field.py) with Python 3 and NumPy | `cumulus.hvvol`. Keep `*.hvvol` in the export include filter. |
| [OceanFoamBake.gd](../tools/OceanFoamBake.gd) and [ReefTissueBake.gd](../tools/ReefTissueBake.gd) | Run each with the same headless script command and `--defaults` to regenerate `breakers.res` and `coral_tissue.res`. |
| [reef_fauna.py](../blender_src/reef_fauna.py) and [echo_array.py](../blender_src/echo_array.py) | Blender 5.2 export commands in the headers rebuild the animals and Echo-7. |

[Asset records](../assets/manifest.json) and [licenses](../LICENSES.md) identify the source maps and credits.
