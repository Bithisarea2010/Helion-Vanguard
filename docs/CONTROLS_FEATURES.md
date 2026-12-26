# Flight guide · Planetfall 2.0.2

**Settings → Controls** shows the active bindings. The same buttons serve different roles in combat, exploration and the camera. On a controller the prompts follow the latest input device. We exercised the controls with simulated Godot gamepad events. Physical controller hardware was not tested.

## Fly

Open **Fly** to choose a destination, spacecraft, time, weather and camera style. The **Enemies** switch is available here, on the title screen and in the flight guide. It defaults to on for new pilots and older profiles without a saved preference. **Begin descent** engages guidance. **Enter orbit** gives you manual flight. **F1** brings up the flight guide. Use the [world guide](WORLDS.md) for the survey sequence, cove route and performance settings.

| Default | Operation |
| --- | --- |
| Y | Toggle enemies without moving the pilot or changing worlds |
| Left / right mouse | Fire guns / launch a missile. Guided missiles need a full lock |
| R / hold Z | Cycle contacts, including turrets and engines / steer toward the intercept point |
| F in manual flight | Cycle primary, secondary and linked guns |
| 1 in manual flight | Release three decoys from one flare cartridge |
| W / S, A / D | Forward or reverse thrust, turn |
| Comma / period | Slide left or right without turning. On a controller, move the right stick sideways |
| Up / Down, Q / E | Pitch, roll |
| Space / Ctrl | Rise or descend. Swim up or dive in deep water |
| Mouse, hold Alt, C | Steer, look around, change camera |
| N | Approach the survey site, land at a selected spot with gear down below 225 m, or launch when parked |
| G / M | Landing gear and flight assist |
| X | Cancel guidance and brake. During a spacewalk, arrest suit drift |
| B / J | Select a planet, then start a transfer while in orbit |
| K | Dock at Meridian or depart from its deck |
| H | Leave the pilot seat when safe |
| F | Use the airlock, board at the ramp, sit down or retrieve a tethered pilot |
| B on foot | Cycle the available markers |
| R on foot | Scan a surface, operate a terminal or recover an underwater recording |
| L / V | Suit lamp and local weather cycle |
| F2 | Show or hide instruments |
| Tab | Journal, discoveries and album |

![Tycho cabin in the survey ship](evidence/planetfall/cabin.jpg)

A fast atmospheric descent increases thermal load. Watch the hull readout and use **X** to cancel and slow down. The local atmosphere, winds and gravity depend on the world. Selene has no atmosphere. When walking aft, let the hatch deploy before stepping onto the ramp.

### Flying by hand

* **Assisted flight** compensates for gravity and low-speed wind. Release thrust to slow down. **X** takes priority even during boost and restores assist. To accelerate again, release the held thrust controls and apply fresh thrust. The stop distance on the chase display is an estimate. Air resistance and transfer-drive braking change it at speed.
* **M** disengages assist. Turn and roll freely while momentum carries the ship along its previous path. Gravity and aerodynamic forces still act on the ship. Use **Space** and **Ctrl** for vertical thrust. In assisted flight these follow local vertical. In inertial flight they follow the ship.
* In assisted patrol flight, hold **Z** with **W** to track a selected contact and slow as you reach firing range. **Shift** overrides the range limit. **R** switches targets.
* For a short hop, hold **Space** to lift off. Lowered gear progressively softens thrust near the surface. **Comma** and **period** move the ship across a clearing. From chase view, tap **C** twice for an overhead landing view. The nose points to the top of the display. The two markers show sideways and forward drift. Try to centre both.
* Below 225 m with gear down in manual flight, **N** checks the ground under the wheels, the hull's path down and your approach speed. Stay at or below 18 m/s, keep the hull level and choose dry, even terrain. **X** cancels. Raise the gear with **G** to use **N** for the original survey site. For a fully manual touchdown, keep the gear down and hold **Ctrl** for a gentle descent. Give the ship room to slow down.
* In a spacewalk, aim the visor and thrust forward to climb or dive. **X** stops drift. Use **F** within 300 m to return to the airlock.

### Patrol rules

The outer picket and pursuit wing can follow the ship into the atmosphere. The third encounter requires orbit. Elysian has a Kraken corvette. Vesper and Selene have Warden destroyers. **R** cycles through the escorts, hull, individual weapons and exposed systems. The starboard screen switches to short-range radar and shows how fast the selected contact is closing.

**N** starts the assisted approach. Attackers hold fire during guidance and leave within 240 metres of the ground. Transfer, docking, walking, EVA and survey photography are protected. A landing restores the hull, both shield faces, ammunition, missiles and flares. A hull breach triggers a short recovery and resets the current world's patrol sequence.

The three waves pay 100, 200 and 300 credits. Completed waves follow you between planets and through fleet deployments during this flight. Switching enemies off dismisses the active encounter without completing it. Re-enable them to resume at the next uncleared wave. Starting a new flight resets encounters. Credits, the enemy preference and the survey journal persist between sessions.

**Controller** — In a live patrol, hold **RB** to fire. With aim assist on, this also tracks the selected contact. Hold **RB** and tap **LB** for a missile, **X** for the next target, **D-pad Up** to change gun groups or **B** for flares. Outside combat, **RB** lets you leave the seat when safe. **Start** opens the guide and the **Enemies** switch.

## Photography

During free flight press **F3** to frame the ship or astronaut. Drag to orbit, use the wheel or **+ / −** to adjust the lens and **[ / ]** to change distance. Press **1**, **2** or **3** for the full suit, upper body or visor on foot. **U** controls focus. **T** follows wildlife when available. **P** takes the photograph. **Esc** returns to the previous view.

In a fleet operation **P** freezes the world and enables free flight. **Enter** or the gamepad accept button saves the shot. Use **P** or **Esc** to leave the camera. The main menu's **Flight log** opens the photo album and shows your combat record.

## Fleet operations

Choose **Fly → Operations** before launch, or open **Esc** in the pilot seat, choose an assignment and select **Deploy**. These scripted engagements use the selected aircraft's fighter configuration. The flight plan and cleared patrols follow you back to orbit. Press **Y** during an operation and confirm **Enemies off / Recall to orbit** to stop fighting without a score. Cancel with **Esc**.

| Flight or weapon | Default |
| --- | --- |
| Pitch and yaw / cockpit head movement | Mouse / hold Alt |
| Thrust and braking / strafe | W and S / A and D |
| Roll / move vertically | Q and E / Space and Ctrl |
| Boost / toggle flight assist | Shift / M |
| Aim and fire / launch secondary weapon | Left / right mouse button |
| Cycle hostiles / select under reticle | R / T |
| Match target velocity / deploy flares | X / G |
| Weapon group / cycle primary | V / F |
| Targeting computer / charge lightspeed | K / hold L |
| Cycle camera / photo mode | C / P |
| Tactical map / pause | B / Esc |

The fighter configuration has its own controls. **A / D** strafe and **X** matches target velocity. Assisted turns use lateral thrust to reduce slip. In free drift, rotating the nose leaves your existing momentum intact. Boost and lightspeed exit have a braking interval. Glancing contact transfers less energy than a head-on impact.

The tactical map is live. **R** selects the next track, with current mission targets first. **T** changes range. Use the wheel or **+ / −** to zoom. The short line shows three seconds of travel at the current velocity. The vertical tick indicates elevation. An edge chevron marks an off-scale track. Press **B** or **Esc** to return with your selected target.

During **Operation Sunfall**, protect the ammunition convoy through two raids to replenish your stores. At the Bastion, knock out the shield generators, radar and launchers. Destroying the hangar also stops reinforcements. Once the reactor goes, follow the amber extraction marker. **AFT** means the marker is behind the camera.

## Hangar

Choose either the combat or survey version. **V** opens inspection. **1–5** select five viewing positions. Drag or use the right stick to orbit. Zoom with the wheel or **+ / −**. Press **Esc** to return to the loadout.
