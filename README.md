# Helion Vanguard · Planetfall

**Godot Lite 2.0.2** · [Download for Apple Silicon](https://github.com/Bithisarea2010/Helion-Vanguard/releases/tag/v2.0.2) · [Flight guide](docs/CONTROLS_FEATURES.md) · [Build from source](docs/BUILD.md) · [Unity Pro edition](https://github.com/Bithisarea2010/Helion-Vanguard-Pro)

![Vanguard intercepting a VEX patrol over Elysian](docs/evidence/patrol/intercept.png)

Fight above Elysian, follow the clouds down to the fjord and step out of the same ship. All eight aircraft can fly patrols and land. For a quiet trip, switch **Enemies** off on the title screen, in the flight plan or in the pause menu. **Y** changes the setting immediately during free flight. The game remembers your choice.

## Flight controls in 2.0.2

In **Fly**, press **X** to brake, even with thrust held. Release the thrust key and press it again to accelerate. **A / D** turn the nose. Use **comma / period** to slide without turning. **M** switches between assisted flight and free drift.

To pick your own landing site, lower the gear with **G** below 225 m, then press **C** twice from chase view. Centre the drift markers, look for a clear patch and press **N** at 18 m/s or less. With the gear up, **N** flies to the survey site. See [flight measurements](docs/V2_PRODUCTION.md) for the handling changes.

## First flight

1. Download **Helion-Vanguard-macOS-v2.0.2.zip** from the [release](https://github.com/Bithisarea2010/Helion-Vanguard/releases/tag/v2.0.2). Extract it and open **Helion Vanguard.app**. The build targets Apple Silicon and macOS 13 or later. It has a local ad hoc signature and lacks Apple notarization. See [build and signature details](docs/BUILD.md).
2. Choose **Fly → Elysian → Begin descent**. Choose **Enter orbit** instead to meet the patrol first. Press **C** for the flight deck. Watch your clearance, speed and hull temperature as the ship passes through the clouds.
3. At touchdown press **H** to leave the seat. Walk aft with **S**, use **F** at the airlock and wait for the ramp. Follow the relay marker and scan with **R**. Use **F3** to pose for a portrait and **P** to take the photograph.
4. Use **F** at the ramp, walk forward to the seat and press **F** again. Launch with **N**, then select the next world with **B** and transfer with **J**. Press **K** in orbit to dock at Meridian.

**High** at 85% render scale is the starting profile. **Settings → Video → Cinema** increases near-field geometry, clouds, shadows and water detail. It costs considerably more GPU time. See [measured performance and limitations](docs/V2_PRODUCTION.md).

| Through the atmosphere | On the ground |
| --- | --- |
| ![Thermal wake rolling over the cockpit during entry](docs/evidence/planetfall/entry.jpg) | ![Golden light through the trees in Elysian's landing valley](docs/evidence/planetfall/meadow.jpg) |
| The thermal model follows speed and air density. Fast entries heat the airframe. | The forest streams around the landing site. Walk through grass, flowers and groves to the water. |
| ![Reflective Pathfinder helmet in the meadow](docs/evidence/planetfall/visor.jpg) | ![Moonveil ray in the survey camera at Linnet Cove](docs/evidence/planetfall/linnet.jpg) |
| Frame the Pathfinder in **F3** with **1–3**. The curved visor reflects the landing site and parked ship. | Select **Linnet Cove / Dive** on Elysian. Recover the Echo-7 recording and photograph both reef species. |
| ![Raptor on the shore of a Vesper canyon](docs/evidence/planetfall/vesper.jpg) | ![Astronaut beside an open ramp on Selene](docs/evidence/planetfall/selene.jpg) |
| **Vesper** has iron mesas, salt flats and brine. Try a landing in a dust storm. | **Selene** is an airless moon. Its weaker gravity changes the approach and the astronaut's stride. |

Read [the expedition guide](docs/WORLDS.md) for planetary dimensions, surface controls, the dive route, weather and tradeoffs between the five graphics presets.

## Orbital patrols

With **Enemies** on, enter orbit and wait for the first contacts. Press **R** to cycle targets, hold **Z** to lead a moving fighter, then fire with the left mouse button. **F** cycles the two guns and linked fire. A completed green lock permits a guided missile on the right button. Press **1** to release flares.

Each world has two fighter patrols and an orbital blockade. The last group escorts a Kraken corvette or Warden destroyer. Target the guns, engines and missile launchers individually, or concentrate fire on the hull. The three clears pay 100, 200 and 300 credits. Land to repair and reload. Switch enemies off mid-fight to dismiss the attack without collecting a bounty.

| Vesper blockade | Tycho cockpit |
| --- | --- |
| ![Warden under fire above Vesper](docs/evidence/patrol/warden.png) | ![Short-range radar tracking an interceptor](docs/evidence/patrol/tycho.png) |

## Fleet operations

Open **Fly → Operations** or use **Esc → Deploy** in the pilot seat. These ten missions use their own battlefields. After the report you can return to orbit around your chosen world. **Y** during an operation highlights **Enemies off / Recall to orbit**. Confirm to leave the operation without a victory or press **Esc** to continue.

Choose **Flight Academy** for training or **Instant Action** for a two-wave engagement. The other eight operations cover patrol, escort, carrier defence, a corvette hunt, a fleet battle, survival, the proving grounds and **Operation Sunfall**.

![Combat through the physical cockpit, with live instruments and the relay in view](docs/evidence/patrol/academy.png)

* **W/S** control thrust. Move the mouse to steer. Hold the left mouse button to fire. With a missile lock, use the right button to launch.
* **R** cycles targets. **T** selects a target near the reticle. Press **G** to deploy flares or **X** to match a target's velocity.
* **B** opens the live tactical scope. Here **R** cycles tracks, placing current objective systems first. **T** changes range. The wheel or **+ / −** zooms. The battle keeps moving.
* **C** cycles the chase, cockpit, orbit and cinematic cameras. **P** pauses for a free-flight photograph. The **Flight log** collects your pictures and records.

| Attack run | Capital systems |
| --- | --- |
| ![The Vanguard making a pass in Instant Action](docs/evidence/planetfall/launch.jpg) | ![A Bastion shield generator selected on the live tactical scope](docs/evidence/planetfall/scanning.jpg) |
| ![The Bastion after generator and hangar destruction](docs/evidence/planetfall/bastion.jpg) | ![Flight recorder plotting the route, eliminations and performance](docs/evidence/planetfall/report.jpg) |

## The hangar

![Vanguard on the Meridian inspection turntable](docs/evidence/planetfall/hangar.jpg)

Choose a fighter, configure its weapons and paint, or inspect its survey variant. Press **V** in the hangar to enter the full inspection view. Use **1–5** to move between the airframe, canopy, engines, hardpoints or landing gear, and stern or airlock. Drag to orbit and use the wheel to zoom.

| Aircraft | Combat role |
| --- | --- |
| SF-3 Wasp | Interceptor built for a quick turn |
| SF-7 Vanguard | Balanced all-rounder |
| SG-9 Hammer | Heavy gunship with reinforced armour |
| SM-5 Raptor | Strike craft with long-range missile locks |
| SR-2 Specter | Low-signature interceptor |
| SA-11 Paladin | Four-engine assault gunship |
| SF-12 Peregrine | Precision interceptor for railgun passes |
| SA-14 Aegis | Shielded escort and strike fighter |

| ![Seated combat pilot and instrument coaming](docs/evidence/planetfall/pilot.jpg) | ![Docking at a rotating Meridian observatory](docs/evidence/planetfall/station.jpg) |
| --- | --- |
| Flight crew in the SF-7 | Meridian approach and landing pad |

## Development

The game uses **Godot 4.7.2 stable**, GDScript and Forward+. Open `project.godot` and run the main scene with **F5**. The models are checked in. Blender is needed only for asset generation.

* [Build and verification](docs/BUILD.md) covers the Mac package, source archive, test commands and content checks.
* [Planetfall production record](docs/V2_PRODUCTION.md) documents the test scope, performance and remaining limitations.
* [Modeling guide](docs/MODELING.md) maps current 3D assets to their Blender generators. [World guide](docs/WORLDS.md) covers terrain, vegetation, storms and water.
* [Production credits](docs/AI_PRODUCTION_CREDITS.md) and [handoff record](docs/ASTRA_CODEX_HANDOFF.md) describe the development workflow.

The screenshots above are Godot game captures. Some use a fixed inspection camera or a scripted test encounter. The [MIT licence](LICENSE) covers the project code. Fonts, textures and optional source audio are documented in [LICENSES.md](LICENSES.md) and [the asset manifest](assets/manifest.json). The distributed Mac application uses the original synthesized flight themes.
