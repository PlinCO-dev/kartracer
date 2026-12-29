# Kartracer

> A Godot rebuild with full kart physics is under way in [`godot/`](godot/README.md). It replaces this version once it has the same features.

An indoor electric go-kart simulator that runs in any modern browser on phones, tablets and desktops. There are outdoor circuits with asphalt, kerbs and grass, and an indoor concrete venue. The indoor venue, the red number 51 kart and the 12-turn Home Twelve layout are modelled on reference photos and video.

## Run it

```
npm install
npm start          # http://localhost:8080
npm test
```

Needs Node 20 or newer. `PORT` and `DATA_DIR` are optional. To race on phones over the same network, open `http://<your computer's address>:8080`. For play over the internet, run `server.js` on any host that supports Node and WebSockets, behind HTTPS. Over HTTPS the game can also be installed from the browser menu as an app, and it opens offline.

## What is in it

| Mode | What happens |
| --- | --- |
| Race | 2 to 10 karts, four rival levels |
| 1 v 1 | One rival, computer or online |
| Time attack | Chase your best lap, the perfect lap or the record holder |
| Drift | Angle, speed and slide length build a multiplier; touching a barrier loses the slide |
| Lap coach | Racing line on the floor, a perfect-lap ghost, live cues, then a turn-by-turn review |
| Online | Lobbies with four-letter codes, up to 10 racers, computer racers to fill gaps |
| Track builder | Drag corners, add tyres and slick patches, undo, test drive, share by code |

Cameras: first person, chase, top down, whole track. Karts: Spark, Arc, Fifty-One, Surge, Tesla Coil (16 to 60 mph). Age groups: Cadet, Junior, Teen, Adult, Masters. Each sets driver weight, size, eye height and which karts are allowed.

Controls: arrows or WASD, Space to slide, C camera, R reset, Esc pause. Shift also slides. Gamepads: left stick, right trigger to drive, left trigger to brake, B to slide. Wheels and unusual pads can be taught in Garage, under Set up controller, which also shows live input bars.

## Handling and sound by surface

| Surface | Grip | What you hear |
| --- | --- | --- |
| Asphalt | 100% | Broad tyre roar, gritty scrub when sliding |
| Concrete (indoor) | 90% | Quiet roll, a clear high squeal, hall echo |
| Kerb | 93% | Low drumming at the pace of the painted blocks |
| Grass | 50%, and it slows you | Soft rumble and rustle, no squeal |
| Slick patch | 45% | Hiss of spray |

All audio is synthesised in `src/engine-sound.js`. The motor follows a spectrum measured from a recording of a real electric kart: two tones 1.4 apart, tied to axle speed, with load and regen changing their balance.

## Driver rig

The driver is a jointed skeleton with real segment proportions. The hips are pinned to the seat; the spine, neck and head ride on damped springs under cornering, braking and power. Hands are solved to the rim at nine and three, heels pivot in front of the pedals and the ankles follow throttle and brake, and the head turns to the next apex. `test/rig.test.js` drives it through full lock, pedal stabs and hard loads in every age group and checks joint limits, hand and heel drift, and elbow clearance.

## How it fits together

| File | Job |
| --- | --- |
| `src/track.js` | Corner-and-radius track format, validity checks, share codes, house tracks |
| `src/physics.js` | Two-axle tyre model, electric motor and regen, barriers, contact |
| `src/line.js` | Perfect lap solver: path first, then speed, then polishing on lap time |
| `src/driver.js` | Computer drivers |
| `src/coach.js`, `src/review.js` | Lap recording, time-loss analysis, review screen |
| `src/session.js` | Rules for every mode |
| `src/online.js`, `src/net.js` | Lobbies and the three ways to connect |
| `src/venue.js`, `sr./kartmodel.js` | 3D venue and karts (three.js) |
| `src/builder.js`, `src/main.js`, `src/engine-sound.js` | Builder, screens, input, cameras, sound |
| `server.js` | Static files, WebSocket relay, shared tracks and lap records |

No build step: edit a file and reload. To add a house track, add an entry to `PRESETS` in `src/track.js`; each corner is `[x, y, radius]` in metres.

## Limits worth knowing

- Each player's own device reports their position and finish time, and the server only relays. That is fine among friends, not for prizes: there is no cheat protection.
- There are no accounts. Lap records and shared tracks live in `data/db.json`, and anyone who can reach the server can add to them.
- The perfect lap is a calculated optimum at 95% of tyre grip, not a recorded one.

Barrier and floor textures were cut from photos of the venue. Trees were rendered with ez-tree (MIT). Third-party: three.js (MIT) and the Saira typefaces (OFL), with licences in `vendor/`.
