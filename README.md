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

New designs start with a sloped medium hull, side shelves over torsion-bar running gear, and an open turret ring. Hover near the centre of the opening to reveal its cube. Click to select the cutout and open its turret parameters. Drag the cube right or up to enlarge it and left or down to shrink it. Drag elsewhere with a cutout selected to move it. Its rim stays on the deck and clear of other cutouts. Placement snaps to the hull centre and longitudinal centreline.

The workshop tracks use double-pin shoes with replaceable chevron pads, two toothed drive crowns, and centre guides between paired road wheels. The idler takes up the remaining belt length when the pitch changes. The running-gear inspector shows the fitted wheel diameter, teeth per crown and links per side.

Choose **Fit default turret** to seat a turret on the selected ring. Use **+** to add another cutout where space permits. The cutout picker identifies the mount being edited. Under **Parts library → Turrets**, save a fitted assembly by name or fit a saved assembly to the active ring.

- **Top bar.** The vehicle's name is in the middle, with Save, New and the design library just to its right. A dot on Save means there are unsaved changes. The small tab under the name drops down the design's description (Escape closes it); the library shows each design's description under its name. **Test** on the far right will take the design to the testing ground; it does nothing yet.
- **Parts library (left).** Icon buttons choose external parts, mantlets or machine guns. Select a part's icon to see its description and figures. Placing parts on a hull comes with the vehicle editor.
- **Parameters toolbox (right).** Icon buttons choose running gear, hull, sponsons, turret or engine.
  - The hull splits into its six plates. Each plate shows its own parameters, followed by the whole vehicle's dimensions.
  - The turret splits into ring and basket.
  - The engine splits into engine, clutch, gearbox, steering and final drive.
  - Each component ends with readouts, such as line-of-sight armour, wheel spacing, clutch margin, top speed and tractive effort. A readout warns when the design won't work as set, for example when road wheels overlap or the clutch would slip.
- Drag a slider, or double-click its value to type one. Choices cycle with ‹ ›, or click the choice for a menu. Every control has a tooltip.
- Both side panels collapse to a slim icon rail.

| Control | Action |
| --- | --- |
| Drag with no cutout selected, or Command-drag | Orbit round the bay |
| Click empty space | Deselect the cutout |
| Right-drag, or Shift-drag | Pan |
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

`--verify` also renders seven views of the hall. It checks contrast, that dust moves over time and that the same fixed time renders the same frame. It also reports GPU time per frame at 2880 × 1800.
