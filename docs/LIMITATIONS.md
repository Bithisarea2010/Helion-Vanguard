# Known limits in Planetfall 2.0.2

## Flight and exploration

* Patrols, transfers, atmospheric entry and surface travel share one flight. The ten scripted fleet operations load dedicated battlefields. Returning from a deployment starts in orbit around the selected world with the chosen airframe, local conditions and earlier patrol clears. It does not resume a precise ground position or an interrupted fight.
* The Enemies setting applies to all three worlds. It clears an active patrol immediately. Inside a scripted operation the switch asks for confirmation because recall ends the assignment. Wave progress lasts for the current flight. Patrol credits and survey progress persist.
* The worlds use compact radii of 12 to 60 km. The flight model uses gravity, air density, winds, lift, drag and heat. Guided landings and interplanetary transfers are tuned for short play sessions. The thermal model is a gameplay approximation.
* The overhead landing check samples all four wheel positions and sweeps the physical hull against loaded obstacles. A newly streamed tree or rock can interrupt an approach. The ship contacts mean sea level. The water surface seen by swimmers can move with the waves. Powered hover and short-range braking are gameplay assists.
* Remote landscapes, objects and vegetation use coarser geometry. The game streams detailed ground, plants and collision shapes close to the observer. Fine leaves and distant rocks do not have individual colliders. Fast approaches can reveal patches changing detail.
* Elysian's Linnet Cove is the authored underwater survey. Selene is deliberately airless and barren. The richest plant life is in Elysian's valleys.
* In combat the live scope supports track selection and ranging. It does not issue orders to allied pilots. The detailed damage targets are on larger ships and stations. Radio calls use text and audio cues.

## Platform and performance

* The downloadable build is **Apple Silicon arm64** for macOS 13 or later. A local ad hoc signature passes integrity checks but has no Apple Developer ID or notarization. macOS may block a downloaded copy. [Build from source](BUILD.md) if required.
* The measured machine was an Apple M1 with 8 GB of memory. Other GPUs, operating systems and physical controllers have not been qualified for this release. Gamepad tests inject events through Godot.
* Allow time on the first launch for shader preparation and the first scene. Start at **High** with 85% render scale. The **Cinema** profile prioritizes detail for photography and can drop below 20 fps. Restart the expedition after selecting a new preset. See the [measurements](V2_PRODUCTION.md).
* The downloadable app and source archives omit six optional MP3s whose redistribution rights are unconfirmed. The game includes the original synthesized flight themes.
