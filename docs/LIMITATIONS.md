# Known limits in Planetfall 2.0.0

## Flight and exploration

* Combat and exploration start separately from the main menu. An exploration flight retains the pilot, ship, cabin and three worlds through transfer, descent and takeoff. A combat mission cannot turn into a ground expedition.
* The worlds use compact radii of 12 to 60 km. The flight model uses gravity, air density, winds, lift, drag and heat. Guided landings and interplanetary transfers are tuned for short play sessions. The thermal model is a gameplay approximation.
* Remote landscapes, objects and vegetation use coarser geometry. The game streams detailed ground, plants and collision shapes close to the observer. Fine leaves and distant rocks do not have individual colliders. Fast approaches can reveal patches changing detail.
* Elysian's Linnet Cove is the authored underwater survey. Selene is deliberately airless and barren. The richest plant life is in Elysian's valleys.
* In combat the live scope supports track selection and ranging. It does not issue orders to allied pilots. The detailed damage targets are on larger ships and stations. Radio calls use text and audio cues.

## Platform and performance

* The downloadable build is **Apple Silicon arm64** for macOS 13 or later. A local ad hoc signature passes integrity checks but has no Apple Developer ID or notarization. macOS may block a downloaded copy. [Build from source](BUILD.md) if required.
* The measured machine was an Apple M1 with 8 GB of memory. Other GPUs, operating systems and physical controllers have not been qualified for this release. Gamepad tests inject events through Godot.
* Allow time on the first launch for shader preparation and the first scene. Start at **High** with 85% render scale. The **Cinema** profile prioritizes detail for photography and can drop below 20 fps. Restart the expedition after selecting a new preset. See the [measurements](V2_PRODUCTION.md).
* The downloadable app and source archives omit six optional MP3s whose redistribution rights are unconfirmed. The game includes the original synthesized flight themes.
