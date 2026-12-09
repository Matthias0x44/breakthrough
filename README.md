# Breakthrough 2

A tank design and testing sandbox for macOS, written in Swift and Metal. It has two apps:
- **Breakthrough 2.app**, a winter proving ground. A reference tank sits on a test stand; its turret traverses, its gun elevates and its tracks run, while the hull stays in place.
- **breakthrough-2-workshop.app**, the design workshop. A medium hull on the assembly floor with the design tools over it: a parts library, a parameters toolbox and the design's name and description, save, new and library controls, and a test button.

All geometry is generated in code, including the track shoes, suspension wheels, terrain, the hall's steelwork and its furniture.

## Open the range

Open **Breakthrough 2.app**. The build targets Apple silicon and macOS 13 or later. To build it for your Mac, install the Xcode Command Line Tools and run the following from the source directory.

```sh
./Scripts/build.sh
open "Build/Breakthrough 2.app"
```

| Control | Action |
| --- | --- |
| **Q** / **E** | Traverse the turret left or right |
| **R** / **F** | Raise or lower the gun |
| **W** / **S** (or **↑** / **↓**) | Run the tracks forward or in reverse |
| Drag | Orbit the camera round its target |
| Right-drag, or Shift-drag | Pan the camera |
| Scroll or pinch | Zoom |
| **C** | Reset the camera |
| **`** | Show or hide the debug readout |
| **1**, **2**, **3** | Snowfall, windblown sleet, clearing sky |
| **Space** | Freeze or resume the weather clock |
| **Control–Command–F** | Enter or leave full screen |

The keys sit at their positions on a US keyboard, so they stay in the same place on other layouts. The debug readout shows the following:
- frame, CPU and GPU times
- simulation steps
- draw calls, instances and triangles
- turret, gun and track state
- camera position

## Open the workshop

```sh
./Scripts/build.sh
open Build/breakthrough-2-workshop.app
```

New designs start with a solid deck. **Hull width** sizes the tub and carries both track runs with it. **Sponsons** sets the overhang and height of the shelves above the tracks. Set overhang to zero for flush sides. Under **Turret**, choose **Add cutout** to open the deck. Hover over the opening to reveal the cube at its centre. Click inside the opening to select the cutout and open its turret parameters. Drag from inside the opening to move it. Drag the cube right or up to enlarge the ring, or left or down to shrink it. A drag that starts outside the opening moves nothing. Its rim stays on the deck and clear of other cutouts. Placement snaps to the hull centre and longitudinal centreline.

Use the toolbar at the bottom of the viewport to switch between selection, face shaping and edge shaping. Drag a highlighted plate to move its linked borders, or drag a seam to change the slope. Shift-click or Command-click adds a face or edge to the selection, or takes it away again. Dragging any selected face moves them all, each along its own direction; a corner shared by two selected faces moves so both stand off by the same distance. A plain click on one face of several selects it alone, and Escape clears the selection.

In face and edge mode the toolbar has two mirror toggles. **Mirror side to side** is on by default: an edit on one flank is copied to the other. **Mirror front to back** copies an edit at one end to the other end. With both on, an edit is copied to all four corners. Mirrored copies show as dashed outlines. Splits and dissolved seams are mirrored too. A panel has a twin only if the seams on the other side match. With side-to-side mirroring off, an edit to one flank of an unsplit hull or turret first lays panels over the shape, so the other flank stays put.

In Face mode, select one or more walls and choose **Vertical** or **Horizontal** under **Split face**. Vertical seams continue through the wall height. Horizontal seams add a level around the assembly. Drag a resulting panel or its edge to shape that section. In Edge mode, **Dissolve seam** removes a player-added division. The grid button snaps drags to 5 cm. The inspector also offers 5 cm nudges. Command-Z undoes a shape edit. The layers button opens the hull roof and lifts all fitted turrets out of view. Its menu also opens the roof of an individual turret. Cutaways affect the view only.

The workshop tracks use double-pin shoes with replaceable chevron pads, two toothed drive crowns, and centre guides between paired road wheels. The idler takes up the remaining belt length when the pitch changes. The running-gear inspector shows the fitted wheel diameter, teeth per crown and links per side.

A new design starts with an empty hull: no engine, gearbox, steering or final drives, and no shafts. Choose a part under the engine toolbox and the hull roof lifts off. A part that isn't fitted offers **Fit the engine** (or the gearbox, steering, final drives), which puts it in the place the layout keeps for it. **Remove** takes a fitted part out, with every shaft to it. Its settings show only once it is fitted. Designs saved before this open with everything fitted and joined.

Fitted parts start unlinked. Every flange without a shaft shows as a small ring in the cutaway. Drag from a ring to its partner to run a straight shaft: the engine's output to the gearbox, and each steering unit to its final drive. The **Shafts** list in the inspector does the same with **Add shaft**, and **Route** or **Remove** for a shaft that's in. The steering units bolt straight onto the gearbox's cross shaft, and the final drives onto the hull sides, so those joints need no shaft. Until every part and shaft is in, the readouts say what's missing and the final drives show the sprockets as not driven. Command-Z undoes fitting, removing and running shafts.

The engine can be almost anything an armoured vehicle carried from the First World War to the end of the Cold War. Its stock setting is the V12 diesel ported from the original Breakthrough's Blender model.
- **Layout.** Inline, vee, flat, W (broad arrow), X, radial (one or two rows), opposed piston or gas turbine.
- **Running gear of the engine itself.** Two- or four-stroke, with loop or uniflow scavenging. Side valves, sleeves, pushrods, an overhead cam or twin cams, with two or four valves.
- **Cooling and fuel.** Liquid or air cooling. Petrol fed by carburettors or injection, diesel with direct injection or a pre-chamber, or multi-fuel.
- **Air supply.** Natural aspiration, a geared supercharger, a turbo, or a turbo with an intercooler.
- **Installation.** A twin installation that gears two engines to one output. Inline and opposed-piston engines can lean, all the way to lying flat.
- **Gas turbine.** Airflow, pressure ratio, turbine inlet temperature and a recuperator.

**Start from a typical engine** at the top of the engine's settings replaces it with one of 17 period engines, grouped by era. Command-Z brings the old one back. Rows that don't apply to the engine hide: a radial asks for rows rather than a bank angle, and a gas turbine shows no cylinders. The header names the engine as it stands, for example "Air-cooled V12 diesel".

The engine's shape is built from modular assets that follow its parameters:
- the crankcase, cylinder banks, heads and valve gear, and finned barrels on an air-cooled engine;
- manifolds, the injection pump or carburettors, magnetos and their harness;
- air cleaners, a blower, turbochargers, the intercooler, a two-stroke's Roots blower and cooling fans;
- for a turbine, its compressor, combustor cans, power turbine, recuperator and reduction gear.

A leaned engine keeps its intake side, with the pump and blower, on top. `ENGINE_GALLERY=1` with `--verify` renders every template from the front and back without a hull.

Drag the engine to slide it along the floor plate. Within 10 cm its centre snaps to the floor's centroid and the centreline. Hold Command while dragging to place it freely. Command-Z undoes a move. The output flange always faces the drive sprockets. The engine stays inside the hull when the hull or the engine changes size, and keeps clear of the gearbox so the propeller shaft's joints never bend more than 10°.

Power isn't a slider. A piston engine's comes from its cycle, worked through from bore, stroke, breathing, compression, fuelling or mixture, aspiration, boost, governed speed and block material. A turbine's comes from its airflow, pressure ratio and inlet temperature. Every gain costs something:
- richer fuelling smokes;
- boost raises cylinder pressure past what an aluminium block takes;
- a cast-iron block is tougher but heavier;
- higher revs wear rings and bores;
- a turbo flattens the torque rise;
- petrol knocks if its octane can't stand the compression and boost;
- air cooling takes fan power;
- a two-stroke burns more fuel;
- a gas turbine drinks fuel at idle unless it has a recuperator. The power curve card shows power and torque across the speed range, with the saved design's curves dashed behind for comparison. Hover over it to read any speed. The readouts add:
- firing order and balance;
- knock margin;
- peak pressure;
- exhaust temperature;
- smoke;
- fuel use;
- heat to the coolant or cooling air;
- fire risk;
- mass and reliability;
- cold starting;
- roof clearance, and any turret basket the engine fouls.

Behind the engine, the propeller shaft bolts to the output flange on the flywheel and runs to the gearbox, ported from the original Breakthrough's gearbox model. The clutch is built into its front end, so the two are edited as one assembly. The gearbox sits on the floor at the sprocket end. Its bevel barrel carries the cross shaft across the hull, with a steering unit on each end and a final drive against each hull side. The final drive's output shaft runs through the plate into the sprocket hub, so it always lines up with the sprocket. Click any of them in the cutaway to select it; they follow the hull and the running gear, so they don't drag. Selecting a part, by clicking it or its tab, glides the camera onto it: the orbit centres on the part, zooms in to frame it (never out) and tips down far enough to see over the hull sides. Right-drag then orbits round that part. A turret cutout works the same, without the tilt. Click empty space or press Escape to deselect, and the camera glides back to the middle of the vehicle at the zoom and tilt it had before. The glide waits until the mouse button is up, so the view never moves under a drag.

**Shaft routing.** Select the engine, gearbox, steering or final drive and choose **Route** next to a shaft that's in. Pick a connection, add a joint, then drag its round handle in the cutaway. The height buttons move the selected joint vertically. Square markers show the fixed flanges. The inspector shows shaft length, the largest joint angle and clearance warnings. Undo works for each drag. Routes are saved with the vehicle and follow their mounting points as the layout changes.

The stock steering outputs couple directly to the final drives. Choose a side connection and **Fit side shafts** to move the transmission inboard when the hull has room. Both side shafts appear and can be shaped independently. **Restore direct couplings** returns the transmission to the sprocket end. The final drive housings and output hubs stay aligned with the tracks.

- **Gearbox.** Its settings start with the clutch: dry or wet multi-plate, a fluid coupling or a torque converter. More plates and stiffer springs hold more torque, but the bell gets longer and the pedal heavier. A coupling has no pedal but slips. A converter multiplies torque at a stall and loses the most power. The gears are cut on the original's 60-tooth centre distance, with no pinion under 12 teeth, so the readouts list real tooth counts. More gears close the gaps between steps, so the engine stays nearer full power after a shift, but the case gets longer and heavier. Coarser teeth (a larger module) are stronger and raise the cross shaft. Synchromesh shifts faster, but its cones take strength from the gears. When the gear lever is out of the driver's reach, a remote lever by the driver's left thigh works it through rods.
- **Steering.** The choices are clutch and brake, controlled differential, double or triple differential, or hydrostatic. Differentials waste less power in a turn. The double, the triple and the hydrostatic unit can pivot on the spot and are steered with a wheel; the others use two levers. A bigger brake drum eases the levers, but past about 440 mm it reaches the floor under the cross shaft, unless a larger gear module raises the shaft.
- **Final drive.** A spur, epicyclic or chain reduction. Spur sets above 6 : 1 and chains above 4.5 : 1 need a second stage. A lower ratio pulls harder and runs slower, and the housing warns if its driven wheel would go through the floor.

The steering asset is where a driver attaches. `DrivetrainLayout.driver` gives frames for the seat's hip point, both grips (lever or wheel rim), the clutch (friction clutches only), brake and throttle pedals, the gear knob and the eye point, plus headroom and the space the driver takes. The workshop draws the seat and controls there, with rods to the steering brakes and the gearbox. A future driver asset can sit in the seat and put its hands and feet on these frames.

Choose **Fit default turret** to seat a turret on the selected ring, or create the first ring on an empty deck. The default turret is a sloped welded shell: flat plates leaning in on every side, angled cheeks either side of the front plate and a short bustle. **Parts library → Turrets** lists five standard shapes to fit instead: **Sloped welded**, **Straight-sided box**, **Rounded cast**, **Low dome** and **Angular composite**. Each is ordinary panels, symmetric side to side, so every face, edge and seam can still be shaped. With a turret selected, **Start from a shape** replaces its shell and keeps its ring and basket; Command-Z restores the old shell. Turret panels are named for the way they face: front, cheek, flank, rear corner or rear. Use **+** to add another cutout where space permits. The cutout picker identifies the mount being edited. Under **Parts library → Turrets**, save a fitted assembly by name or fit a saved assembly to the active ring.

- **Top bar.** The vehicle's name is in the middle, with Save, New and the design library just to its right. A dot on Save means there are unsaved changes. The small tab under the name drops down the design's description (Escape closes it); the library shows each design's description under its name. **Test** on the far right will take the design to the testing ground; it does nothing yet.
- **Parts library (left).** Icon buttons choose external parts, mantlets or machine guns. Select a part's icon to see its description and figures. Placing parts on a hull comes with the vehicle editor.
- **Parameters toolbox (right).** Icon buttons choose running gear, hull, sponsons, turret or engine.
  - The hull splits into its six plates. Each plate shows its own parameters, followed by the whole vehicle's dimensions.
  - The turret splits into ring and basket.
  - The engine splits into the engine itself, the gearbox with its clutch, steering and final drive.
  - Each component ends with readouts, such as line-of-sight armour, wheel spacing, clutch margin, speed in each gear, lever effort and tractive effort. A readout warns when the design won't work as set, for example when road wheels overlap, the clutch would slip or the steering units don't fit.
- Drag a slider, or double-click its value to type one. Choices cycle with ‹ ›, or click the choice for a menu. Every control has a tooltip.
- Both side panels collapse to a slim icon rail.

| Control | Action |
| --- | --- |
| Right-drag | Orbit round the bay |
| Shift–right-drag, or middle-drag | Pan |
| Drag inside a ring | Move the cutout |
| Drag the cube at a ring's centre | Resize the cutout |
| Click a part, a cutout or a part's tab | The camera glides to it and orbits it |
| Click empty space, or Escape | Deselect the part or cutout; the camera recentres |
| Click a part in the cutaway | Select the engine, the gearbox (clutch included), steering or a final drive |
| Drag from a flange ring to its partner | Run a shaft between two fitted parts |
| Scroll or pinch | Zoom |
| **Command–S** / **Command–N** / **Command–O** | Save, new design, design library |
| **Command–[** / **Command–]** | Show or hide the parts library or the parameters toolbox |
| **Command–0** | Reset the camera |
| **Option–Command–P** | Performance readout |

Designs save as JSON in `~/Library/Application Support/Breakthrough 2/Designs`, one file per vehicle name. Renaming a design and saving it writes a new file and leaves the old one in place.

## Code layout

| Module | Contents | Imports Metal or AppKit |
| --- | --- | --- |
| `BTCore` | Maths, mesh building, transforms, the scene graph, cameras and draw batches | No |
| `BTSim` | The fixed-step clock and the test-stand simulation of turret, gun and tracks | No |
| `BTDesign` | The vehicle design document, its parameters and readouts, the parts catalogue, and saving and opening designs | No |
| `BTScene` | The proving ground, the workshop hall, the reference vehicle's parts and pivots, and track paths | No |
| `BTRender` | The range and workshop renderers, shared GPU helpers, shader source and material maps | Yes |
| `BTShell` | The Metal view that collects keyboard and pointer input, the debug readout and frame capture | Yes |
| `Breakthrough2` | The range app: window, menus, the frame loop and verification | Yes |
| `Workshop` | The workshop app: the SwiftUI design overlay, the camera, the frame loop and checks | Yes |

Keeping Metal and AppKit out of the design, simulation and vehicle code means that code can move to another platform unchanged. Physics stays in pure Swift as well. Shaders shared by both renderers live in `Common.metal`, which each renderer compiles ahead of its own file.

`Scripts/build.sh` compiles each module with `swiftc`. `Package.swift` describes the same modules for editors and newer toolchains. The 5.8 version of the Swift package manager in the Command Line Tools can't load package manifests on its own, so the build script doesn't depend on it.

The simulation runs at a fixed 120 Hz. Each displayed frame runs however many whole steps have come due. It then draws the vehicle part of the way between the last two states, so motion stays smooth at any frame rate. Track speed is set directly for now. A later milestone drives it through the engine and transmission, and moves the hull with a physics body.

## Rendering

The scene uses metre-scale geometry, flat normals, lightly quantised projected vertices and a nearest-neighbour resolve. The renderer caps its internal resolution at 1024 × 720 and keeps the window's aspect ratio.

Each mesh is uploaded once. Every frame draws all copies of a mesh with one instanced call, using transforms from a scene graph: hull → turret → gun, hull → road wheels and hull → track shoes. The shoes follow a belt path wrapped round the end wheels, and neighbouring shoes share their pin points. Wear, grime, edge chips and markings are worked out in each part's resting position, so they stay fixed to a part as it moves.

The sun's shadow of the static range is drawn once and cached. Each frame copies the cached shadow and adds the moving parts to it.

Opaque surfaces, a procedural cloud sky and depth-tested precipitation share a floating-point scene target. The final pass applies lamp scatter, highlight bloom, tone mapping and subtle film grain. The shader source ships in the app and compiles on the Mac's GPU at launch.

Twelve seamless material tiles provide colour, cavity, normal, roughness and metallic data. Worn coating follows mesh edges, cast steel and track contact surfaces reflect the sky differently, and cement darkens near the ground. The workshop floor has a separate power-floated finish with trowel marks and fine, flush aggregate. The included maps are ready to use. To reauthor them, edit `Scripts/bake-materials.py` and run it with Python, NumPy, SciPy and Pillow. It writes to `Sources/BTRender/Materials`. Then rebuild the app.

The workshop renders in five passes:
1. The sun's depth over the hall, drawn once and cached.
2. Surfaces and dust motes, lit by the sun through the skylights, windows and doorway and by eight pendant lamps.
3. The hall air, at half resolution. It marches through the sun's depth map to form shafts, and adds glow round the lamps.
4. Glare, exposure, tone mapping and grain, at scene resolution.
5. The nearest-neighbour blow-up to the window.

## Checks

```sh
"Build/Breakthrough 2.app/Contents/MacOS/Breakthrough2" --check-scene
"Build/Breakthrough 2.app/Contents/MacOS/Breakthrough2" --verify Build/Frames
```

`--check-scene` checks the following without a GPU:
- geometry
- material resources
- that the Swift and Metal buffer layouts match
- camera framing
- the vehicle's moving parts:
  - turning the turret carries the gun round the turret's centre
  - the track path is a closed loop
  - one shoe-length of travel moves each shoe into the next shoe's place
- the simulation:
  - the clock runs the right number of fixed steps
  - turret speed and gun elevation stay within their limits
  - the same inputs always produce the same result

`--verify` also renders frames through the app's own Metal pipeline:
- fixed-time PNGs at 1280 × 800 and 768 × 768
- a frame with the turret, gun and tracks moved
- a view from the far side of the vehicle

It checks frame contrast, visible changes with time, weather and movement, and that the same fixed time always renders the same frame. Frame capture needs a Metal device.

```sh
Build/breakthrough-2-workshop.app/Contents/MacOS/breakthrough-2-workshop --check
Build/breakthrough-2-workshop.app/Contents/MacOS/breakthrough-2-workshop --verify Build/WorkshopFrames
```

`--check` runs without a GPU and covers the following:
- Every parameter starts inside its range and on its step, clamps at both ends, and reads back the value it displays.
- Readouts stay finite at every extreme, and the overlapping-wheel and slipping-clutch warnings fire when they should.
- A saved design reads back identically, and a design from a newer format is refused.
- File names are safe, and the library skips files that aren't designs.
- Every part, category and component has an icon.
- The hall geometry is finite, the bay is clear, and the camera bounds stay inside the walls.
- Mirrored splits, moves and dissolved seams reach every twin panel and nothing else. Two selected neighbours move their shared corner once, and a flank and glacis selected together stand off equally. Front-to-back mirroring works on an unsplit turret. A one-sided edit lays panels and keeps its selection. Shift-click adds and removes faces, and a drag on one face moves the whole selection.
- Every standard turret shape, on rings from 1.2 to 2.4 m, covers the ring collar and keeps its panels in order. Each is symmetric side to side, survives a save and builds a sound mesh. A new turret takes the default shape, and undo reverses **Start from a shape**. `TURRET_GALLERY=1` with `--verify` renders each shape from the front quarter, the side and above.
- Every engine template lands within its period's power band and stays reliable. Every arrangement's assets stay inside their module boxes. 300 random engines build finite meshes that sit on the floor inside their envelopes. `ENGINE_REPORT=1` prints each template's power, mass and reliability.

`--verify` also renders seven views of the hall. It checks contrast, that dust moves over time and that the same fixed time renders the same frame. It also reports GPU time per frame at 2880 × 1800.
