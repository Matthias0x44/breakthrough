# Breakthrough 2 — Weapons systems build plan

## The first playable build

A player fits a gun to the front of their turret. It looks right from outside. They lift the roof, use the handwheel to depress the barrel and see the back of the gun rise towards the roof. At that angle, a full recoil cycle catches the roof lip. They drag the mount slightly lower, scrub the same cycle again and see daylight between the two parts. Then they take the vehicle to the range and try the revised mount from the same starting position.

Build that whole loop with one gun first. It gives the player a reason to care about the turret they shaped, teaches one mechanical relationship through motion, and makes an edit worth testing. The main engineering decisions should be where an assembly lives, what moves with it, and what space it needs through a complete cycle.

## What the player builds

| Assembly | What the player controls | What they can see or feel |
|---|---|---|
| Gun assembly | Start with one complete medium gun. Later, swap between compact and long assemblies with authored profiles. | The external silhouette, internal footprint and handling change together. The longer assembly can be harder to package in a small turret. |
| Mount and mantlet | Pick a compatible mantlet, drag the mount on the turret face, and adjust how far it sits in or out. | The opening follows the mount. The barrel pivots around a visible axis. Moving the mount changes where the rear of the gun passes inside the shell. |
| Elevation and traverse | Set preferred travel stops by posing the assembly. Try a manual or powered drive in a later pass. | The handwheel, gun and turret move together. The player feels the difference in response and settling when aiming on the range. |
| Ready rack | Choose a rack, snap it to an interior surface, rotate it and load its visible slots. | A compact rack is easy to tuck away. A larger one buys more ready rounds but can occupy space the gun or turret needs. The rack visibly empties on the range. |
| Secondary mount | Later, fit a coaxial module or a separately aimed hull or sponson module. | A coaxial gun follows the main gun’s pose. A hull-mounted gun keeps its own local arc when the turret turns. |

Keep fixed connections automatic. The barrel, breech and cradle arrive as a working assembly. The player gets a placement handle wherever there is a meaningful choice, as with the workshop’s shaft routes. A coaxial mount should follow its parent without asking the player to connect every moving part. Add further component splits only when swapping or repositioning one produces a distinct decision on the bench.

## Workshop interaction

1. **Fit.** Select a turret face and choose **Fit gun**. Show a ghost of the whole assembly, including its interior portion through the cutaway. Snap to the face centreline or an existing compatible socket. A bare turret remains a valid saved design.
2. **Place.** Drag across the face to position the mount. Use a separate depth handle along the gun axis. Keep the camera stationary during the drag. Let one Undo restore the mount, opening and attached parts together.
3. **Exercise.** Select **Cycle** to move through rest, full travel and return. A scrubber lets the player stop anywhere. Elevation and turret traverse remain available so the player can pose the assembly at a troublesome angle and repeat the cycle there.
4. **Diagnose.** At first contact, stop the preview and highlight the two touching surfaces. Give one specific readout, such as “Breech contacts turret roof during recoil.” Show a faint outline of the attempted pose while selected. Keep the player’s angle and scrub position when they change the mount so they can see whether the edit cleared the clash.
5. **Keep or test.** Allow an unfinished design to save. A clash limits the affected motion or cycle on the range. Returning to the workshop restores the selected part and edit view.

Use the existing parts library for browsing, the right inspector for the selected assembly and the viewport for placement. The most useful readouts are achieved travel, the first obstruction and ready rounds. Show the extra handles and motion outlines only while the player is working on that assembly.

## Build order and acceptance gates

| Stage | Build | Advance when |
|---|---|---|
| 1. One gun on the bench | One complete gun, one mantlet, a turret-face opening, placement and depth handles, cutaway picking, elevation and a scrubbable recoil cycle. Seed a saved example with the roof clash described above. | A player can fit the assembly, recognise the clash, correct it and repeat the cycle. A saved and reopened turret reproduces the same pose and clearance. |
| 2. The same vehicle on the range | Wire the workshop’s existing **Test** button to a stationary test lane. Support aim, fire, reset and return. Use a visible impact mark, a swinging steel plate, a mechanical report and a short settling motion. Use the workshop’s fitted geometry and travel limits. | Move the mount on the bench and repeat the same range exercise. A pose blocked on the bench is also blocked on the range. Reset restores the target and test state. Returning preserves the design and undo history. |
| 3. A meaningful choice of assemblies | Add a compact gun, a longer gun and a second mantlet with a visibly different interior footprint. Add manual and powered aiming responses. Let players swap compatible modules in place and try each on the same turret. | Two configurations both complete the range exercise, and a player can explain why they prefer one for this particular turret. Swapping one part preserves the rest of the assembly and its placement wherever it still fits. |
| 4. Physical stowage and repeat use | Add rack placement, slot counts and a visible reload cycle using authored handling profiles. Start with a turret ready rack. Add hull reserve stowage once ready-rack use is readable. | Firing empties the correct slots. Moving a rack can clear an obstruction. A rack fixed to the hull stays put through traverse, and resetting a range session never consumes the saved design’s loadout. |
| 5. Other hosts and local damage | Extend the mount system to casemates, coaxial parts and the existing sponson armament options. Add simple game damage states for mount drive and feed, each with a visible symptom and a bench reset. | A two-turret vehicle can cycle either assembly independently. A casemate obeys its local travel stops. Disabling one mount leaves the others usable, and saved turrets transfer cleanly between compatible vehicles. |

Stages 1 and 2 make the first release candidate. Additional families, ammunition variants and damage detail can wait until swapping a single assembly and retesting it is enjoyable.

## Implementation in the current project

- **Design ownership.** Put the fitted gun assembly on its owning turret, with a stable part ID and a mount transform relative to its face. Store rack placements relative to their host as well. The current turret library already saves a turret assembly. Extend that payload so a saved turret carries its gun and its turret-mounted rack. The vehicle owns hull-mounted equipment.
- **One pose calculation.** In BTDesign, derive the attachment frames and clearance volumes from the saved design. Resolve hull, turret traverse, mount elevation and gun recoil in that order. A hull rack branches from the hull frame, a turret rack branches from traverse, and the mantlet’s moving section follows elevation. Use those same poses for workshop meshes, picking, clearance previews and range rendering.
- **Contact through motion.** Use simple collision shapes attached to moving parts. Check the swept motion between poses so a thin roof lip cannot disappear between two samples. Return the first contact pair and pose. In the model checker, keep one example where both ends of a cycle are clear but the path between them is blocked.
- **Runtime state.** Keep trigger input, cycle progress, remaining rounds and temporary damage in the range session. Advance them with the existing fixed simulation step. Author flash, sound, impact and camera feedback separately so their timing can be tuned without changing workshop geometry.
- **Compatibility.** Existing bare turrets and older saved designs should load as they do today. The basket already stores a ready-round count. Keep that count on legacy designs until the player fits a physical rack, then derive capacity from its slots. A library import should report a fit conflict on its new host and retain the saved assembly for adjustment.
- **Verification.** Extend the workshop checks with mount persistence, parent transforms, mirrored placements, swept contact, undo/redo and two independent turrets. Add repeatable cutaway frames at rest, full travel and first contact. For the range, replay a short input sequence and compare pose, cycle state and rack count across frame rates.

## First playtest

Give someone the turret with the roof clash and ask them to make it complete a cycle, then hit the hanging plate. Watch where they look when motion stops and whether they discover the correction in the cutaway. If they solve it by reading a warning and nudging numbers blindly, improve the contact highlight, scrubber and handles before adding another gun. If they deliberately try a second placement and return to the range to compare it, the loop is doing its job.
