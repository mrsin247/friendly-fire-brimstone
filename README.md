# FRIENDLY FIRE & BRIMSTONE — Greybox v0.1

A switchable first-person / third-person comedy shooter in Godot 4.3+
(tested on 4.3; Ben's Godot is 4.7), built from Ben and Gem's
"Game Design Pitch" thread: bureaucratic mercenaries fighting turf wars
over petty zoning disputes, in a comic-book world that knows it's failing.

**This is v0.1, a greybox.** One blockout map, one placeholder rifle,
the FPS/TPS camera rig, and the halftone toon shader. No characters,
no second map, no game modes yet — Gem's recommendation was to lock the
camera rig and the look first, and that's what this is.

## Open it

Open `project.godot` in Godot, then run the project (F5). You spawn on
the south road of the cul-de-sac, facing the Golden Lawn Flamingo.

## Controls

- **WASD** move, **SHIFT** sprint, **C** toggle crouch (or hold **CTRL**),
  **SPACE** jump, **MOUSE** look
- **V** switch first-person / third-person (over-the-shoulder)
- **CLICK** fire the rifle (full-auto), **R** reload
- **E** use a storm drain (or crouch-slide into one)
- **ESC** release the mouse (click again to grab it back)

## What the greybox covers

- **Suburbia Cul-de-Sac-ocalypse, simplified (~195m playable; the
  concept map is ~400m):** four floating asteroid-chunk ground pieces
  over a void, jagged crosshatched rock under the turf, a central
  cul-de-sac with the Golden Lawn Flamingo on its island, 8 box houses
  with peaked roofs (one boomerang roof, two tilted carports, three
  oversized TV antennas), a strip-mall block with a coral awning,
  chunky picket fences, cross-shaped asphalt roads.
- **Trampolines (3):** bounce pads that launch you ~7.8m up with a
  horizontal boost in your input direction — enough to clear the
  two-story roofs.
- **Storm drains (2 pairs):** hop in with E or by crouch-sliding in;
  a 0.45s panel-wipe transition pops you out the paired drain with a
  forward impulse and a little upward pop. 2s cooldown per pair.
- **Shooting targets (3):** coral boards in the cul-de-sac. Shoot one
  and it tips over with a "THWACK!", then pops back up.
- **Comic-book look:** custom toon shader — 2–3 band stepped diffuse,
  Ben-Day dots only in the mid-tone shadow band, solid ink in deep
  shadows, flat punchy highlights, neon cyan/magenta rim light.
  Inverted-hull outlines on the gun and the flamingo. Floating
  onomatopoeia: "PING!" on hits, "BOING!" on trampolines, plus static
  "DRIP..." under a leaking hose and "BUZZZ" over a transformer box.
  Floating mailboxes and fire hydrants drift off the perimeter.
- **HUD:** crosshair, hit marker, HP, ammo, camera mode, speed, help line.

## The camera rig (the core of this build)

Both views aim at the **exact same crosshair convergence point**.
The aim ray always starts at the FPS eye (the Head node) and runs
along the head's forward axis. In third-person the shoulder camera is
placed behind the head every frame and `look_at()`s that same aim
point, and the gun fires along the same ray — so the crosshair means
the same thing in both views, with no floatiness. See
`scripts/player.gd`: `aim_origin()`, `aim_dir()`, `aim_point()`,
`_update_tps_camera()`.

## Tuning — Gem's numbers

All of Gem's design numbers live in the code as named constants.
Change one, run the scene, feel it.

### Movement & physics (`scripts/player.gd`)

| Constant | Default | What it does |
|---|---|---|
| GRAVITY | 22.0 | m/s² — snappy arcade gravity, not 9.8 |
| WALK_SPEED | 6.5 | m/s |
| SPRINT_SPEED | 9.5 | m/s |
| CROUCH_SPEED | 3.2 | m/s |
| JUMP_VELOCITY | 9.2 | m/s (~1.9m peak) |
| GROUND_ACCEL | 65.0 | m/s² toward wish direction on ground |
| GROUND_FRICTION | 55.0 | m/s² decel with no input on ground |
| AIR_ACCEL | 18.0 | m/s² air control |
| EYE_STAND / EYE_CROUCH | 1.6 / 0.85 | crouch drops the camera 0.75m |
| CROUCH_LERP_RATE | 6.25 | m/s — the 0.75m drop takes 0.12s |
| MOUSE_SENS | 0.0022 | mouse look |
| AIM_DISTANCE | 100.0 | m — far aim point when nothing is hit |
| TPS_BACK / TPS_RIGHT / TPS_UP | 3.4 / 0.7 / 0.55 | m — over-the-shoulder camera offset |

### Weapon speed multipliers (`scripts/weapon.gd`)

| Constant | Default | What it does |
|---|---|---|
| SPEED_MULT (rifle) | 1.0 | current weapon's move-speed multiplier |
| Knife / Handgun | 1.15x | defined in the tuning notes — no such weapon yet |
| Machine Gun | 0.82x | defined in the tuning notes — no such weapon yet |

### Rifle (`scripts/weapon.gd`)

| Constant | Default | What it does |
|---|---|---|
| FIRE_INTERVAL | 0.092 | s between shots (~650 RPM) |
| MAG_SIZE | 30 | rounds per mag (infinite reserve in greybox) |
| RELOAD_TIME | 1.4 | s |
| RANGE | 200.0 | m hitscan range |

### Trampolines (`scripts/trampoline.gd`)

| Constant | Default | What it does |
|---|---|---|
| BOUNCE_VELOCITY | 18.5 | m/s up (~7.8m apex, clears two-story roofs) |
| HORIZONTAL_BOOST | 1.25 | x horizontal speed, redirected along input |

### Storm drains (`scripts/storm_drain.gd`, `scripts/player.gd`)

| Constant | Default | What it does |
|---|---|---|
| TRANSITION_TIME | 0.45 | s comic-panel wipe |
| COOLDOWN | 2.0 | s per drain pair |
| Exit impulse | 12.0 fwd / 4.5 up | m/s on leaving the paired drain |

### Shader (`shaders/toon.gdshader`)

| Uniform | Default | What it does |
|---|---|---|
| band_mid_low / band_mid_high | 0.15 / 0.45 | NdotL band that gets Ben-Day dots |
| dot_density | (320, 180) | halftone dot grid across the screen |
| dot_size | 0.30 | dot radius inside a cell |
| rim_power / rim_strength | 4.0 / 0.55 | neon rim falloff and strength |
| ink_color | per material | indigo-black #12101E (characters/gun), sepia-ink #261C1A (architecture) |
| crosshatch | false | diagonal hatch lines in the mid band (rock uses true) |
| outline_width | 0.03 | `shaders/outline.gdshader` — inverted-hull line weight |

### Palette (Gem's spec — `scripts/map_builder.gd`)

Mint green #7ED6B8, buttercream yellow #F6E27F, flamingo coral
#FF6F61, asphalt charcoal #2B2D35. Ink shadows are never pure black.

### Designed by Gem, not in v0.1 yet (recorded here so the numbers
### don't get lost — they belong to characters, weapons, and modes
### that don't exist in the greybox)

- **Golden Flamingo (CTF flag):** carry speed 0.88x (5.7 walk /
  8.3 sprint); carrier can still use Handgun + Knife. Polka beacon:
  standing/sprinting = continuous 35m audio loop + floating musical
  notes above the carrier every 0.8s; crouch-walk below 3.5 m/s
  muffles it to a music-box plink, 6m radius, notes stop.
- **Barnaby's Cannonball:** launch up 11.0 m/s + 6.0 m/s forward,
  slam down at 28.0 m/s after 0.35s (or on crouch-press mid-air).
  Shockwave 7.5m outer / 3.0m inner heavy zone; 65 damage inner
  falling to 20 at 7.5m; enemies get 16.0 m/s horizontal + 8.5 m/s
  vertical impulse; 25.0 N·s to RigidBody3D props.
- **RPG rocket-jump:** blast radius 5.5m; up to 140 direct / 85
  splash on enemies; shooter takes flat 0.35x self-damage (max 30 HP
  point-blank — 2–3 jumps per life); lift = direction from explosion
  to player, scaled 19.5 m/s, minimum upward y 0.65.
- **Onomatopoeia grenade bounces:** heavy impact words ("KRAK!",
  "KA-BOOM!", "THWACK!") get a StaticBody3D convex-hull child for
  0.45s (bounce 0.75, friction 0.2), then collision disables as they
  fade — a frag grenade can ricochet off a fresh "KRAK!" mid-air.
- **Fighter readability (shape + color block, reads at 80m):**
  Brick = Box/Square, nervous refrigerator in a tie (white shirt,
  navy vest, yellow bike helmet); Mags = Inverted Triangle
  (rust-orange apron, brass/steel prosthetic left arm, glowing
  welding goggles); Vex = Tall Diamond/Needle (caution-tape trench
  coat, hazard stripes, glossy cyan visor); Brenda = Hourglass/Sharp
  Angles (magenta/plum power suit, razor shoulder pads, white hair
  buns with yellow pencils); Barnaby = Circle/Sphere (teal floral
  shirt, bright red ceremonial cape, barrel chest).

## Files

| File | What it is |
|---|---|
| `project.godot` | Godot 4.3 project (GL Compatibility renderer) |
| `main.tscn` | Main scene: environment, sun, map, player, HUD |
| `player.tscn` | Player: capsule, head, FPS + TPS cameras, gun pivot |
| `scripts/player.gd` | Movement + FPS/TPS camera rig + shared aim point |
| `scripts/weapon.gd` | Hitscan rifle: fire, tracer, reload, hit marker |
| `scripts/map_builder.gd` | Builds the whole greybox map at runtime |
| `scripts/trampoline.gd` | Trampoline bounce |
| `scripts/storm_drain.gd` | Drain teleport pairs |
| `scripts/target.gd` | Shooting targets that tip over |
| `scripts/hud.gd` | Crosshair, HP, ammo, mode, speed, help, fade |
| `scripts/smoke_test.gd` | Headless smoke test (see below) |
| `shaders/toon.gdshader` | Halftone toon shader |
| `shaders/outline.gdshader` | Inverted-hull outline shader |

## Verification (this machine, Godot 4.3 headless + Xvfb)

- All 8 scripts pass `--check-only`: 0 errors.
- Headless editor import: clean, exit 0.
- Headless run of the main scene, 300 frames: 0 script errors.
- Xvfb run of the main scene, 300 frames: 0 script errors (the one
  log error is ALSA finding no sound card in this VM; Godot falls
  back to the dummy audio driver — not a build issue).
- Headless smoke test (`godot --headless -s
  res://scripts/smoke_test.gd`): loads the scene and exercises fire
  (ammo 30 → 29), reload, FPS→TPS toggle, crouch, trampoline bounce
  (velocity.y = 18.5 exactly), and a storm-drain teleport (exits at
  the paired drain, moving forward). PASS, 0 script errors.
- The "Parameter m is null" dummy-renderer noise in headless logs
  also appears in the SS Miller baseline — not a build bug.

## Honest gaps

- Not run on real Windows or in Ben's Godot 4.7 copy; mouse feel,
  real input, and version opening are unproven until the Sarah PC test.
- No real mouse/keyboard input was exercised here — firing, camera
  switching, crouching, and the drain were verified by the headless
  smoke test calling the same code paths input would call.
- The greybox map is ~195m across, not the concept's ~400m — it is a
  blockout to prove the camera rig and the look, not the final scale.
- No characters, abilities, second map, or CTF/dog-tag modes yet.
  Their design numbers are recorded above so they are ready when
  those pieces get built.
- The TPS camera pulls in when a wall is behind you, but there is no
  full collision-aware boom yet — in tight corners the camera can
  still clip a roof edge.
