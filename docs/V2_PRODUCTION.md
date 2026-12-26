# Planetfall 2.0.2 · Flight handling

Hold **W** for a straight run, turn with **A / D** and press **X** with **W** still down. The brake wins. Release the thrust key and press it again to accelerate. **M** switches between assisted and inertial flight. In free flight, **comma / period** move the ship sideways. In fleet operations, strafe with **A / D** and use **X** to match a target.

## Choosing a landing site

In free flight with the gear down below 225 m, press **C** twice from chase view. Keep the nose at the top and use the forward and sideways markers to judge drift. At 18 m/s or less, **N** checks the slope, water, all four wheel positions and the hull's path down. A newly streamed obstacle can interrupt a descent. Press **X** to cancel. With the gear up, **N** still takes you to the survey site.

![Overhead landing view with lateral and forward drift scales above Elysian](evidence/handling/landing-view.png)

## Measurements from the Vanguard

[HandlingProbe](../tests/HandlingProbe.gd) runs repeatable controls against the actual force model. These figures compare the same 60 Hz exercises over Elysian. They describe this hull and starting state.

| Exercise | 2.0.1 | 2.0.2 |
| --- | ---: | ---: |
| Turn after 100 ms of steering | 0.47° | 5.32° |
| Extra turn after releasing a half-second steering input | 13.62° | 4.16° |
| Speed after 1 s of braking from 120 m/s with thrust held | 180 m/s | 0 m/s |
| Travel during that second | 150.50 m | 26.18 m |
| Slip angle 1 s after a powered turn | 23.99° | 0.15° |
| Drift over 8 s at a hover in 22 m/s wind | 2.551 m | Below 0.001 m |

[PilotHandling](../tests/PilotHandling.gd) checks eight mission fighters at simulated 30, 60 and 120 Hz. The Vanguard held 128 m/s at cruise and had 14.73° slip after the 60 Hz quarter-turn. [ApproachContact](../tests/ApproachContact.gd) measured 1.99 to 2.10 m of wheel rollout in the same three rate cases. [BootMotionProbe](../tests/BootMotionProbe.gd) measured a 12.9 cm walking stop and 6.9 cm peak vertical eye movement in one step over a 19 cm curb.

## Verification for 2.0.2

Godot 4.7.2 stable, Forward+ on Metal, Apple M1. Across 27 headless test runs, 3,314 checks passed. Three windowed runs passed 213 checks including captures. The unified flight test exercised a patrol through touchdown. The mission test covered ten operations and all eight fighter setups. The [local approach](../tests/LocalLandingProbe.gd) rejected an obstructed site, moved to a clearing, cancelled and resumed descent, landed within 1 cm of the selected point in that run, and walked the pilot off and back into the ship. Gamepad tests used simulated events. These runs do not establish frame rates on other Macs. See [reproduction commands](BUILD.md) and [limits](LIMITATIONS.md).

The build used a clean source archive excluding optional MP3s. All 114 asset digests and 95 pack checks passed. The arm64 ZIP passed an integrity check. Its extracted app matched the build, passed strict ad hoc signature verification and replaced the previous app on the test Mac. The installed release ran the Elysian descent at High, 85% scale and 1280 × 720. It reported 15.5 km in orbit, 901 K peak skin temperature, zero speed on the ground and a validated descent.

---

## Planetfall 2.0.1 · Unified flight

## How to reproduce the new flight

Choose **Fly → Elysian → Enter orbit** in a Vanguard. With **Enemies** on, the first two contacts approach after the introduction. Hold **Z** to line up, left-click to fire, and right-click with a solid green lock. Toggle **Y** to dismiss the encounter without a bounty. Turn it back on, clear the wing and wait for the next wave. **N** starts the assisted approach and **H** leaves the seat after landing.

[Controls and patrol rules](CONTROLS_FEATURES.md) · [Test commands](BUILD.md) · [Limits](LIMITATIONS.md)

![A Vanguard on Elysian at Cinema detail](evidence/patrol/landing.png)

## Flight and rendering changes

* The new [patrol controller](../scripts/patrol/FlightPatrol.gd) follows the ship across origin shifts. [Flight guns](../scripts/patrol/FlightGuns.gd) use the fleet weapons, missiles, flares and damage receivers. The first two wings can follow the ship into atmosphere. The third encounter pairs escorts with a Kraken or Warden in orbit. The blockade hulls have lighter shields and armour than their fleet counterparts.
* The title, flight planner and pause guide share one enemy preference. The ten scripted assignments keep their mission directors and separate battlefields. The [deployment probe](../tests/DeploymentProbe.gd) starts from Vesper with a Raptor, checks keyboard confirmation and returns to peaceful orbit with weather, progress and credits intact.
* Escorts screen approaching bombers. Attackers can yield a blocked lane, flank around cover and reacquire. The cockpit has moving switches, defence warnings and a live scope. The engineering console plots heat and stress. Hull coatings, exhaust, atmospheric light, clouds, foliage, water and ground relief use the selected graphics tier. Fleet environments have storm cells, ice rings, eclipse shading and mineral detail.

## Verification for 2.0.1

Godot 4.7.2 stable, Forward+ on Metal, Apple M1, 8 GB. The 24 headless runs passed **3,096 checks** across the deterministic suites, controller events, continuous flight, both capital encounters and the three-world traversal. Counts include assertions and may vary with harness settings. The gameplay and UI probes used isolated profiles. No physical gamepad was tested.

| Windowed run | Passed | Coverage |
| --- | ---: | --- |
| MenuProbe, full audit | 117 | Title and planner switches, controls, navigation, keyboard focus and descent to Selene |
| QualityProbe | 146 | Ten operations, eight fighter builds, training, scope and HUD |
| UnifiedFlight | 43 | Two kills, one missile, flares, 100 credits, another wing crossing into atmosphere, touchdown and cabin |
| BlockadeProbe, Vesper | 18 | Escort and turret targeting, cease-fire, live gunnery, destruction and single payment |
| DeploymentProbe | 14 | Dispatch, confirm recall by keyboard and recover the flight plan |
| CabinProbe | 24 | Instruments, moving airlock, spacewalk and return |
| ExpeditionViews | 7 | Fixed Cinema views with live terrain, atmosphere and vegetation |

The blockade probe begins after two recorded clears. It uses live weapons against intact opponents. It does not establish a full campaign win or a difficulty rating. The 2.0.1 captures in [the patrol gallery](evidence/patrol/) are direct Godot frames.

## Cinema workload

Fixed Elysian views at 1280 × 720, full 3D scale, **Cinema**, day 0.049, 120 rendered frames per view. Frame timing excludes scene preparation and screenshot readback. The first coverage took 44.3 seconds on this run. Use **High** at 85% scale for play on this Mac.

| View | Mean fps | Median frame | 95th percentile | Triangles |
| --- | ---: | ---: | ---: | ---: |
| Landed Vanguard | 15.67 | 63.41 ms | 68.96 ms | 6,645,024 |
| Meadow | 21.13 | 46.59 ms | 51.97 ms | 3,077,430 |
| Shore | 26.55 | 37.02 ms | 41.47 ms | 1,117,494 |
| Forest | 20.92 | 47.45 ms | 50.97 ms | 2,962,775 |

The source archive passed all 114 content digests. The ZIP was extracted and compared with the build. Both bundles passed strict signature verification. All 93 packaged resource and configuration checks passed, including the version, patrol code and exclusion of editor tools and optional MP3s.

The extracted release executable passed the guided Elysian descent with a Vanguard at High, 85% scale. It reached orbit at 15.5 km, peaked at 1,350 m/s and 901 K, then landed with 3.40 m of clearance after 28.1 simulated seconds. The first scene took 49.5 seconds to prepare. The OS printed a sandbox extension warning when the app launched from the private temporary directory. The run completed with four captures, a validated flight summary and exit code zero.

---

## Historical production record for Planetfall 2.0.0

The remaining sections describe the earlier build and its original navigation.

**Godot 4.7.2 stable** · Forward+ · Metal · Apple M1 with 8 GB of memory

Planetfall integrates the original combat game and the expedition prototype. The main menu leads to independent combat and exploration scenes. They share flight controls, graphics settings, airframe families, instruments, photography and audio. The exploration scene retains the ship, its cabin and the astronaut while crossing the atmosphere and leaving the vehicle.

## What changed

* **Flight.** Two atmospheric worlds and an airless moon use inverse-square gravity. Winds alter the relative speed used for lift, drag and heating. Heating, hull temperature and entry effects track the flight. Gear, suspension and terrain clearance determine whether the ship settles. The pilot can interrupt guidance, walk the cabin, use the pressure lock, deploy the ramp and return to orbit.
* **Worlds.** A double-precision origin and a moving local coordinate frame keep the surface usable at orbital distances. The terrain streamer keeps a parent patch in place until its children are ready. Walking, ship contact, plants and terrain draw on a shared seeded surface. Elysian's fjord leads to a dive site with a recoverable survey recorder and two photographable animal species.
* **Vehicles and crew.** Eight fighter designs have separate survey builds. The cockpit has working avionics. Inspection cameras can frame the canopy, engine nozzles, weapons and landing gear. The articulated pressure suit has a close portrait view with a local reflection captured for the visor.
* **Combat.** Formation flying, attack choices, evasion, turret arcs and projectile impacts use the rebuilt fleet. A pilot can select systems on the live tactical scope. The sortie report includes a map of the flight and events from the engagement. Operation Sunfall tracks resupply, objective destruction and extraction.

[Flight guide](CONTROLS_FEATURES.md) · [Planet and weather systems](WORLDS.md) · [Model generators](MODELING.md) · [Build and test commands](BUILD.md)

## Fresh source archive

The game was imported into a clean directory from `git archive` without editor caches or the optional playlist. The content checker verified 114 SHA-256 digests. The 18 headless suites below ran at a fixed 60 Hz with `--defaults --original-score`. They passed **2,880 assertions with zero failures**.

| Suite | Passed | Suite | Passed |
| --- | ---: | --- | ---: |
| RegressionSuite | 259 | ExploreMath | 48 |
| CombatModels | 185 | CombatTactics | 98 |
| DirectorProbe | 25 | FleetGeometry | 940 |
| TurretProbe | 349 | AsteroidProbe | 67 |
| GiantProbe | 17 | AirframePhysics | 112 |
| FlightDynamics | 156 | BerthDynamics | 156 |
| TransferTest | 66 | SuitDynamics | 255 |
| OceanProbe | 39 | ReefGardenProbe | 73 |
| WildlifeProbe | 17 | WeatherPhysics | 18 |

Separately, eight headless PlanetProbe tours passed **682 assertions**. Each survey hull visited Elysian, Vesper and Selene. The 24 landings and return flights included different starting worlds and quality profiles. Headless results establish simulation and state transitions. The visual checks below required a renderer.

## Rendered integration tests

These checks ran in the Godot editor runtime during development. The [screenshots](evidence/planetfall/) are in-engine captures. Some use a controlled camera or staged encounter.

| Sequence | Passed | Scope |
| --- | ---: | --- |
| Menu | 113 | Mode selection and navigation |
| Hangar | 269 | Sixteen configurations and five inspection angles |
| Combat | 146 | Ten operations, eight fighters, flight, weapons and tactical scope |
| Sortie | 23 | Victory, defeat, debrief and replay |
| Operation Sunfall | 54 | All twelve campaign stages including resupply and extraction |
| Planet tour | 104 | Continuous three-world journey, walking, boarding and launch |
| Cove study | 94 | Shore, swimming, scans, wildlife portraits and return |
| Meridian | 42 | Docking and departure |
| Controller | 36 | Simulated Godot events |
| Visor | 32 | Reflection capture and portrait |
| Weather | 33 | Weather changes in the rendered scene |

The sortie and campaign tests place the ship at checkpoints, advance timer conditions and inject damage to exercise mission logic. They do not establish difficulty or a full unassisted win. Separate live combat runs exercised flight, targeting and projectile fire. The automated test profile avoids writing to a player's saves.

## Distributed Mac application

The build uses the arm64 release template. The export editor reported two ObjectDB instances at shutdown. The export completed, the extracted bundle matched its input byte for byte, and strict signature verification passed before and after archiving. The editor runtime then checked the packaged resource database independently and passed all **89** checks. The release executable was launched separately.

In a 1280 × 720 window on **High** with 85% render scale, the Vanguard began 15,500 m above Elysian. The flight recorder measured peak speed of 1,350 m/s, a maximum skin temperature of 901 K and peak heat fraction of 0.166. Landing validation passed at 28.1 seconds of flight with 3.40 m of clearance at the reference point. Time to scene readiness was 49 seconds in this run. The settled view ran at approximately 34 fps. Image captures during approach can stall rendering.

A separate run of the packaged app used the Instant Action bot. It reached the second wave and fired 173 shots by the last recorded sample. Seven screenshot readbacks and initial loading interrupted rendering. A second run without screenshots recorded 229 shots and cleared the hostile fighters in both waves. Both harnesses exited with status 0 on their wall-clock cutoffs. The remaining corvette objective prevents treating these timed runs as mission victories.

## Cinema performance

These separate measurements used 120 frames per fixed camera at **1280 × 720, Cinema, 100% render scale** on the same M1. Simulation was frozen during sampling. The numbers exclude scene loading and image readback. The harness continues to service streaming and lighting at each stationary viewpoint. They measure the cost of the visible scenes. Mission frame rates will vary.

| Elysian view | Frames/s | Median frame | 95th percentile | Rendered triangles |
| --- | ---: | ---: | ---: | ---: |
| Valley reveal | 20.35 | 49.67 ms | 51.84 ms | 1,114,099 |
| Parked ship | 14.67 | 67.91 ms | 74.05 ms | 6,688,418 |
| Meadow | 20.12 | 49.61 ms | 53.99 ms | 3,077,430 |
| Shore | 23.66 | 42.39 ms | 45.24 ms | 1,117,494 |
| Forest | 19.72 | 50.46 ms | 55.11 ms | 2,973,153 |

Start at **High** on this hardware. Cinema is useful for close photography when detail matters more than responsiveness. The scene and renderer can be more demanding at Retina resolutions. See [known limits](LIMITATIONS.md) for signing, platform coverage, controller testing and content scope.
