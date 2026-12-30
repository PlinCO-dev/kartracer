# Kartracer, Godot build

Indoor kart simulation in Godot 4.7 (Compatibility renderer, one codebase for web, mobile and desktop). Two tracks, picked in the menu: Indoor 350, which it opens with, and Home Twelve.

Open `project.godot` in Godot 4.7 and press F5, or build the web version:

    GODOT=/path/to/godot python3 godot/tools/export_web.py     # writes godot/build/web

The script also copies the build to `play/`. Commit that folder: the site publishes it at `/godot/`, which the main address opens, when it reaches `main` (see `_redirects`). The older browser game is at `/classic/`.

It needs the 4.7 export templates. Serve the folder over http.

| Keys | |
|---|---|
| Arrows or WASD, Space | steer, throttle, brake |
| C, R, Esc | camera, reset, menu |
| Tab or M, L | marshal's map and log, order by position or best lap |
| T, 1 to 0 | tyre data and the dials, once the advanced settings are unlocked |

Gamepads, racing wheels and touch work without set-up. In the menu, the d-pad or left stick moves, A picks, B or Start carries on. While driving, the right stick looks around: a light push pans, a firm one snaps to the left or right, down is the rear view (`core/look_around.gd`). On a touch screen the button with the steering wheel switches tilt steering on and off; the engine has no motion sensors in a browser, so `tools/shell.html` reads them. The page goes full screen on the first tap or key press, which is the soonest a browser allows (`core/full_screen.gd`).

## Where things are

- `core/kart_physics_solver.gd` 240 Hz physics, no engine bodies, nothing allocated while stepping: twisting frame, unilateral tyre contacts, solid rear axle, Magic Formula tyres with heat, electric motor or two-stroke with clutch, rear brake, steering column with self-aligning torque and kerb kickback, HDPE barriers.
- `core/kart_specs.gd` every number for each kart. `core/kart_input_provider.gd` all input devices.
- `kart/driver_rig.gd` seat, spine, arms, wrists, re-gripping, feet and gaze. `kart/kart_view.gd` draws it.
- `scripts/driver_biomechanics.gd` how the driver's body answers the forces: lean, pitch, a neck that swings with the force on its own looser spring, kerb trembling, gaze and a nearly level helmet. It only reads the kart (`KartContactSolver.driver_telemetry`), and `DriverRig` applies it just before solving the arms. The mass shift the physics uses comes from `DriverRig.lean`, which it does not touch. `test/body.gd` checks both, and the same script on a Mixamo-style skeleton with `SkeletonIK3D`. Add `gvec` to the command line for force arrows.
- Optional helmets, picked in the menu (`KartView.HELMETS`): `tools/helmet_shapes.py` holds the outlines, panels and paint traced from a side picture, and `python tools/make_helmets.py` turns them into `assets/models/helmets/` and `assets/textures/helmets/`; then run `--import` and `setup_imports_and_materials.gd`. `test/helmets.gd` checks them.
- Driver model: `tools/driver.py` sculpts it, `tools/fix_driver_anatomy.py` finishes it in Blender (shoulders, back against the seat, stand-up suit collar, balaclava, joint loops, skin weights, texture atlas) as `assets/models/driver_rigged.glb`, and `tools/make_suit_textures.py` tailors the suit maps for `materials/mat_driver_suit.tres`. Rivals wear the same suit, dyed in their colours through `suit_mask.png`. The resting pose, elbow flare and forearm twist are constants at the top of `DriverRig`. They are looks only: the weight that shifts in the physics uses the `LEAN_` constants there. The seat, wheel and driver sit where side-on photos of real karts have them (`fit` in `tools/kart.mjs`). After changing any of this, rebuild from `godot/`, in this order:

      node tools/kart.mjs
      godot --headless --path . -s tools/rest_pose.gd
      python tools/driver.py
      blender --background --factory-startup --python tools/fix_driver_anatomy.py
      python tools/make_suit_textures.py
      blender --background --factory-startup --python tools/make_marshal.py     # the marshal wears the same suit
      godot --headless --path . --import
      godot --headless --editor --path . --script res://tools/run_editor_script.gd -- res://tools/setup_imports_and_materials.gd
- Two steering wheels, picked in the menu (`KartView.set_wheel`). Both share the same rim circle at nine and three, so one pair of sculpted hands fits. `tools/driver.py` sculpts each hand by itself: the right index finger lies along the rim, the left hand is closed.
- Pace: both karts are power-capped so that a perfect lap of Home Twelve takes 21.5 s on sealed concrete at 55 % steering and 62.5 % grip. `test/pace.gd` searches for that lap and fails if it drifts.
- Contact: every kart is a Jolt body (`kart/kart_contact_solver.gd`) driven by the 240 Hz solver, as long and wide as its model: `KartSpecs.BUMPERS` is the outline, or a kart's own `outline`, and `test/hulls.gd` fails when the two part (`-- print` traces a new model). Jolt settles karts against barriers, tyre stacks, bollards and each other (`world/barrier_world.gd`), layers 1 to 4. `test/contact.gd` checks each kind of hit and that the engine leaves the handling alone; `test/race.gd` runs ten karts for two minutes (`--fixed-fps 20`).
- Floor: `tools/concrete.py` draws the concrete for both tracks, a warm gritty beige. `shaders/slab.gdshaderinc` adds the joints and the rubber. No tyre marks are painted on: the floor starts clean, and `world/tyre_rubber.gd` adds rubber under every wheel of every kart, by its load and slip, on a grid of tiles 7 m wide. Rolling leaves next to nothing, cornering a little and sliding a black streak, so the line darkens lap by lap. A tile takes 64 KB once it is marked, and the graphics card holds about 8 MB for a whole track. A restart wipes it. `test/rubber.gd` checks it.
- Wear: barriers start as new. Where a kart rubs, `world/barrier_wear.gd` adds rubber and scratches to a small picture of that one barrier, as much as the force for each metre asks for: thin lines at bumper height from the bodywork, a broad black band from a rear tyre, scratches only when it digs in. `shaders/wear.gdshaderinc` draws it. Only marked barriers take up memory (37 KB each and as much again on the graphics card). `BarrierWorld.tidy` looks round every five seconds: a barrier left alone for `TIDY` seconds is made new, and beyond `WORN` worn ones the oldest are, never in view or next to a kart. A restart clears them all. `test/wear.gd` checks it.
- Barriers: every one is a body of its own (`world/barrier_block.gd`), loose on the floor and pinned to its neighbours (`world/barrier_chain.gd`). A hit takes up the play in the joints and runs outwards along the row: most movement where it was hit, less and later with every barrier further, until friction has used it up. A kart runs into the mass of what hangs together there, not of one barrier. Nothing else holds them: a hard crash folds the row, also across the track, until another row, a pillar, a marshal's stand or the railing stops it (`LAYER_SOLID`). Long rows are worked out at every second or third tick only. Shoves and dents (`shaders/dent.gdshaderinc`) stay until the barrier is tidied (see Wear) or the race restarts. The slider in the menu and beside the track, or keys 7 and 8, sets the weight for each 2 m, 5 to 150 kg, 20 to begin with (empty plastic kart blocks are about 12 to 25, water-filled ones up to 150): light rows are shoved further and over a longer stretch, heavy ones dent more. A second slider, or keys 9 and 0, sets how strongly a hit moves the row, 25 to 1000 %, 200 to begin with: the row takes the square root of that of what the kart gave, 100 % is just that. Time out: when a barrier stands more than 80 cm into a lane, or its row 3.5 m out of place (`BarrierWorld.unsafe`), `RaceDirector` calls a time out. Red flags, everybody stops, the barriers slide home as new, the karts line up where they were, in order and 5 m apart at least, and a countdown starts the race again. The race clock stands still and that lap does not count. `test/timeout.gd` checks it. Barriers nobody touches are asleep and cost nothing. `test/chain.gd` checks the wave, `test/contact.gd` the blows.
- Rivals: `race/racer.gd`, `race/ai_driver.gd`, `race/ai_wall_recovery.gd`. They share the player's kart, grip and power. Each has its own pace, skill (steadiness, reaction, how often it slips up) and nerve (how close it follows, which gaps it goes for), in `AiDriver.DRIVERS`. They hold their grid lane to turn 1, leave a kart's width beside anyone, keep a braking gap and pass only on open stretches. `test/rivals.gd` checks that.
- Marshals: `race/flag_control.gd` stands about one every 50 m behind the barriers (`sites`) and decides which flag each shows, and to whom: green, yellow, red, passing, black, mechanical, white, chequered. Yellow is waved at the last post before the trouble and held at the one before that. The passing flag goes to a kart being lapped, or one that has held up a faster kart for four seconds; it is held out still, turned to that kart, and rivals then lift and let the other by. Black (every second speed cut) and mechanical (three hits over 700 N s on the wall) mean pull over and stand still for three seconds. Four karts standing together bring the red flag. The race length is in the menu. `world/marshal.gd` is the model, flag and board; `world/marshal_character_controller.gd` is how a marshal stands, waits, looks and flags. It drives any humanoid skeleton (Godot, Mixamo or ours), starts every marshal from a seed of its own, and is tuned in the Inspector: open `scenes/marshal.tscn` and pick Body. While waiting they keep the yellow ready, low at the side (`ready_flag`). `world/signal_flag.gd` the cloth (a Verlet net pushed by the air it moves through) and `shaders/flag.gdshader` the patterns. `tools/make_marshal.py` (in Blender) makes the model from the driver's body. `test/marshals.gd` checks all of it.
- Race control: `race/race_director.gd` counts hits from behind (three bring four seconds at half power), ghosts stranded karts and sets local yellows. Shown by `ui/timing_tower.gd`, `dash_strip.gd`, `marshal_banner.gd` and `marshal_overlay.gd`. `audio/kart_collision_audio.gd` makes the knocks and scrapes. `test/director.gd` sets up each rule on purpose.
- Set-ups by driver level are in `KartSpecs.TIERS`. Average (42.5 / 52.5 / 130) is the default, and a menu button returns to it.
- Menu: `ui/menu.gd` has a page for the race, one for options and one for the advanced settings, which are for testing: floor, set-up, dials, barriers, tyre data. A passcode opens that page, and with it the dials beside the track and their keys, until it is locked again or the game restarts. The code only holds its SHA-256 (`PASS`). It keeps the settings out of the way and is no protection. `core/keep.gd` saves what the player picked; tests keep theirs in memory.
- Dials: Steering (keys 1, 2), Grip (3, 4) and Power (5, 6; 100 % is the venue setting, 50 to 500). `test/dials.gd` fails if a dial stops changing how the kart drives on any kind of control.
- Steering: 100 degrees of wheel either way for 30 of tyre (3.3 to 1), true Ackermann from wheelbase and track (`spindles()`), 350 to 450 degrees a second at the wheel. `KartInputProvider.max_steer` tapers the lock with speed for everything but a real racing wheel. Hubs, tie rods and pitman arm are drawn from the solver's own spindle angles.
- `audio/surface_audio_profile.gd` one row per floor material. `tyre_audio_model.gd` turns slip, load, wheel speed and surface into sound for each wheel. `graph.js` plays it with Web Audio, `native_kart_audio.gd` with the engine mixer. Tyre and road noise follow a recording of a real indoor electric kart (`KartAudio.tune`). The electric motor is a soft hum an octave below the recorded whine, with nothing left between 2 and 5 kHz (`motor_hz`). Motors and everything else are two groups with a switch each in the options. The driver's view is slightly muffled; other cameras hear it open.
- `world/hall.gd`, `shaders/` the arena, with baked light and exact reflections of the light grid.
- Indoor 350: `tools/indoor350.json` holds its corners. `world/indoor_hall.gd` puts `scenes/indoor_track.tscn` in the game (`scripts/track_decal_manager.gd` is no longer used, see Floor). The walls karts hit are `BarrierWorld`'s, not the scene's own bodies. To rebuild it, run from `godot/`, in this order:

      node tools/track.mjs indoor350
      python tools/pack_textures.py          # reads raw_textures/<material>/, or makes placeholders
      blender --background --python tools/generate_blender_track.py
      godot --headless --path . --import
      godot --headless --editor --path . --script res://tools/run_editor_script.gd -- res://tools/setup_imports_and_materials.gd
      godot --headless --editor --path . --script res://tools/run_editor_script.gd -- res://tools/build_and_assemble_scene.gd
- `tools/build_assets.sh` regenerates the track data, kart, light bake and sculpted driver (needs Node, Blender as `$BLENDER`, and Python with numpy, scipy, Pillow and scikit-image).

## Tests

    for t in run rig audio human pace dials contact director race body driver menu helmets rivals hulls marshals wear rubber; do godot --headless --path godot --fixed-fps 20 -s test/$t.gd; done
    godot --headless --path godot --fixed-fps 20 -s test/race.gd -- indoor350

`test/human.gd` drives like an ordinary keyboard player (on/off keys, a fifth of a second late) and fails if the karts spin or keep hitting barriers. Run it after any change to handling.
