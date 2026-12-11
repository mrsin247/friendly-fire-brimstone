# FRIENDLY FIRE & BRIMSTONE — v0.6.1 (trigger net widened, live input table)

A switchable first-person / third-person comedy shooter in Godot 4.3+
(tested on 4.3; Ben's Godot is 4.7), built from Ben and Gem's
"Game Design Pitch" thread: bureaucratic mercenaries fighting turf wars
over petty zoning disputes, in a comic-book world that knows it's failing.

**v0.6.1 widens the trigger net.** Ben played v0.6 and R2 shoot /
L2 ADS STILL didn't register, though his pad verifies in a
gamepad checker and works everywhere else on his phone — his
triggers speak a spelling the defaults (RT axis 5/7, LT 4/6)
don't hear. v0.6.1 polls **every axis (0–11) and button (0–20)
on every connected pad, every frame**, learns rest for all of
them, and remap capture catches a pull/press on any of them.
The CONTROLS screen gains a **LIVE INPUT table** (every axis
value + bar, every button lit while held, per pad), a guided
**FIND MY TRIGGERS** flow (pull R2 binds SHOOT, pull L2 binds
ADS, to whatever actually moves), and a one-tap **SHOULDER
LAYOUT** fallback (SHOOT on R1, ADS on L1 hold, grenade/interact
on d-pad up/down) if triggers never reach the game at all.
Press/release travel thresholds dropped to 0.32/0.16 for
short-travel triggers; hysteresis and always-unlatch kept.

**v0.6 was the controls-and-guns build.** Ben played v0.5 on a
gamepad, loved the models, and called the problems: R2 (RT)
didn't shoot at all on his pad, R3 shot when it should be melee,
and his buddy's fire latched on "more like a toggle than a
button." v0.6 fixes all three and adds what he asked for: ADS on
left-trigger hold, a real weapons system (assault rifle, handgun,
machine gun, frag grenades — Gem's retuned numbers), Ben's exact
gamepad layout, and a **CONTROLS screen** (HUD button or lobby)
that detects the pad, draws it with every control labeled by its
action, remaps any action to any button or trigger, and runs a
guided stick calibration. Triggers are now read raw with per-pad
calibration (rest value learned — 0, -1, or inverted +1 — press/
release hysteresis, release always unlatches) instead of through
a fixed InputMap axis binding, and the HUD readout shows the last
pad event (axis number + value, or button number) plus live RT/LT
state so any remaining pad weirdness names itself.

**v0.5 put the first two roster characters in the game.** Ben
sent concept sheets (in `concept-art/`) and asked for models:
Brick "The Intern" Vance and Mags "Scrapheap" Kowalski are now
built procedurally in `scripts/character.gd` — limb pivots are
the animation rig, so idle bob, run cycle with arm/leg swing,
gun-hold aim pose, and death flop are all posed in code. You
play as Brick (visible in third person; FPS keeps the viewmodel
rifle), bots wear a Mags/Brick mix under their BOT-n tags, and
multiplayer remotes are Brick until character select lands.
Silhouettes and palettes match the sheets: Brick is the boxy
intern (yellow safety helmet, glasses, navy utility vest, red
tie, big tan backpack); Mags is the inverted triangle
(rust-orange apron, oversized brass mech left arm, goggles up,
ponytail, tool belt). Collision is still the capsule; damage
numbers unchanged. Vex, Brenda, and Barnaby are not modeled yet.

**v0.4.1 was an input hotfix on top of v0.4.** Ben installed v0.4
and still couldn't shoot or host. Root causes found in code:
(1) the project disables mouse-from-touch emulation, and Godot's
Button only listens for mouse buttons — so every on-screen button
(FIRE, PLAY ONLINE, HOST ROOM) was dead to touch while the stick
and drag-look worked; buttons now answer real screen touches
(`scripts/touch_button.gd`). (2) Every joypad binding was locked
to device 0, and Godot's built-in ui_accept has no joypad button
at all — a pad could move the lobby selector over HOST ROOM but A
did nothing; all joypad bindings now accept any device, R3 is a
fire fallback beside RT, and the lobby handles A (activate) / B
(close) itself with a bright focus outline. A small input readout
in the HUD corner (last input device, pad name/id, live FIRE
state) names what the game sees if anything still fails.

**v0.4 was a greybox with bots and a real arena.** Ben played
v0.3 on his Pixel and called it: the map was a T you run back and
forth on, houses were solid boxes, there was nobody to shoot, and
shooting had no visible feedback. v0.4 answers all four: 5 bots
roam and fight back (solo and in multiplayer rooms), the map is a
looped arena with 8 enterable houses and an enterable strip mall,
shooting has fat tracers/muzzle flash/kick/sound/damage numbers,
and lobby connection failures surface in plain words with a
timeout and a CANCEL button instead of spinning silently. Still
one placeholder rifle, no roster characters or game modes yet.

## Play it on your phone (v0.6 APK)

`Friendly-Fire-Brimstone-v0.6.apk` — install it on the Pixel 8a
(sideload: tap the APK, allow install from this source if it asks;
if Play Protect blocks, More details → Install anyway; open it
from Files/Downloads, not from inside Drive; copy the GitHub link
into Chrome proper if the in-app browser download leaves no file).
Same signing key as v0.2–v0.5, so it installs right over them.
GitHub release v0.6 has the APK attached. Solo play drops you
straight into the arena with 5 bots — no lobby needed to get a
fight. **Everyone in a room must be on v0.6** — the version check
rejects older clients with a plain-words message.

## Multiplayer (v0.3, bots added v0.4)

Room-code play through a Cloudflare relay — no port forwarding, works
behind NAT:

1. Tap **PLAY ONLINE** on the HUD (or press **TAB**, or gamepad
   **START**) to open the lobby.
2. Type your name. To host, tap **HOST ROOM** — you get a join code.
   Read the code to your friend.
3. To join, type the code and tap **JOIN**.
4. The lobby lists everyone in the room with their HP. You're in the
   game as soon as you host or join — the lobby is an overlay, not a
   waiting room. Close it and play; reopen it any time to check the
   roster or **LEAVE ROOM**.

Up to 8 players per room. Everyone is Brick with a name tag
(character select comes later). All v0.6 weapons work in rooms:
held gun syncs (remote players and bots show the right weapon),
gun damage is shooter-reported and clamped host-side, melee and
grenade damage are computed host-side, pickups vanish/return for
everyone together. Death respawns you after 3 seconds.
**Bots fight in rooms too**: the host simulates the same 5 bots and
broadcasts them to clients, so a two-player room is a 7-fighter
match. If connecting fails (no WiFi, relay unreachable, wrong code,
version mismatch) the lobby says so in plain words, shows elapsed
seconds while connecting, and offers CANCEL — no silent spinning.
Solo play needs no lobby: bots are already roaming.

**How it works:** a Cloudflare Worker (`friendly-fire-relay`) with one
Durable Object per room code relays packets between players over
WebSocket (`wss://friendly-fire-relay.benmiller8291.workers.dev/room/<CODE>`).
The host is peer 1 and calls the damage; if the host leaves, the room
closes for everyone (no host migration yet). Relay source is in
`relay/worker.js` and is excluded from the APK. Firebase profiles /
XP / friends come after this build — nothing account-based is in v0.4.

## Open it on desktop

Open `project.godot` in Godot, then run the project (F5). You spawn on
the south road of the cul-de-sac, facing the Golden Lawn Flamingo.

## Controls

All three schemes drive the **same Input actions** and the same
code paths — there is no parallel movement logic for touch or
gamepad. Gamepad bindings and stick calibration live in
`scripts/pad_config.gd`, persist to `user://pad_config.cfg`, and
apply at startup; keyboard/mouse/touch are never touched by a
remap.

**Gamepad — Ben's layout (PlayStation names, Xbox in brackets)**
- **Left stick** move, **right stick** look (calibrated — see below)
- **L3** (left-stick click) run/sprint, with a jog animation
- **R2 [RT]** shoot, **L2 [LT]** hold to aim down sights (ADS)
- **R3** (right-stick click) melee knife, **R1 [RB]** grenade
  (hold to see the dotted arc, release to throw)
- **L1 [LB]** interact/use (storm drains)
- **Triangle [Y]** camera, **Square [X]** reload, **Circle [B]**
  crouch, **Cross [A]** jump
- **D-pad left/right** cycle weapons (up/down unassigned),
  **Start** lobby
- In the lobby: d-pad / left stick move the selector, **Cross/A**
  activates, **Circle/B** closes.

**CONTROLS screen (HUD button, or in the lobby)** — gamepad setup:
detects the connected pad (name/id) and draws a standard-schema
diagram with every control labeled by its current action, live
stick dots, and live trigger bars. Tap an action, then press any
button or pull any trigger to bind it (conflicts swap; the screen
says what swapped). **FIND MY TRIGGERS** walks it for you: pull
R2 to bind SHOOT, pull L2 to bind ADS, to whatever axis/button/
device actually moves. **LIVE INPUT** swaps the diagram for a
full table — every axis 0–11 with live value and bar, every
button 0–20 lit while held, for every connected pad — so pulling
R2 shows exactly what the pad calls it. **SHOULDER LAYOUT** is
the fallback if triggers never arrive: SHOOT on R1/RB, ADS on
L1/LB hold, grenade/interact on d-pad up/down. **RESET DEFAULTS**
restores Ben's layout. **CALIBRATE STICKS** runs the guided flow:
tap START, leave the sticks alone (center capture), rotate both
sticks in full circles (range capture), tap DONE — center offset,
deadzone, and scale are computed, saved, and applied to move/look.
Usable by touch, mouse, and gamepad (d-pad/stick navigate,
Cross/A select, Circle/B back). While it is open, gameplay input
is locked and trigger synthesis is suspended, so capture pulls
can't shoot the gun.

**Trigger handling (v0.6, net widened in v0.6.1):** RT/LT are not
InputMap axis bindings. `pad_config.gd` polls **every axis
(0–11) on every connected pad** with per-pad calibration: the
rest value is learned per device+axis (pads rest at 0, -1, or
inverted +1), press at 0.32 travel / release at 0.16 with
hysteresis, and release always unlatches. Defaults listen on
both common spellings (RT 5 or 7, LT 4 or 6); FIND MY TRIGGERS
or a manual remap binds the exact axis/button Ben's pad sends.
The HUD readout (top-left) shows the last pad event — `axis 5 =
0.83` or `btn 8 dn` — plus live RT/LT/FIRE state, so pulling R2
reads back exactly what the pad sends.

**Keyboard / mouse**
- **WASD** move, **SHIFT** sprint, **C** toggle crouch (or hold **CTRL**),
  **SPACE** jump, **MOUSE** look
- **V** switch first-person / third-person (over-the-shoulder)
- **CLICK** fire, **right-mouse hold** ADS, **R** reload
- **F** melee, **G** grenade (hold for arc, release to throw),
  **1/2/3** direct weapon, **Q** cycle weapon
- **E** use a storm drain (or crouch-slide into one)
- **TAB** lobby, **ESC** release the mouse (click to grab it back)

**Touch (shows only on touchscreens / Android)**
- **Left virtual stick** move, **drag the right side** to look
- **FIRE** shoot (hold), **ADS** aim (hold), **MELEE** knife,
  **SWAP** cycle weapon, **GREN** grenade (hold for arc, release
  to throw)
- **JUMP**, **RLD** reload, **USE** storm drain, **CAM** camera,
  **RUN** sprint (hold), **CRCH** toggle crouch
- Hold buttons release by touch index even if the finger slides
  off the button — fire/ADS/sprint/grenade can never latch on.

## Weapons (v0.6 — Gem's retune, 100 HP baseline)

Start with assault rifle + handgun. Machine guns and grenade
refills are arena pickups (glowing ring + label, walk over,
20s respawn): MGs on the north road and inside the strip mall,
grenade refills at three street spots. Bots 2 and 4 carry machine
guns; the rest keep rifles. HUD shows current weapon, mag, and
grenade count. Infinite reserve ammo; mags refill on respawn.

| Weapon | Damage body/head | Rate | Mag | ADS zoom / move | Notes |
|---|---|---|---|---|---|
| Assault rifle | 24 / 38 | 600 RPM auto | 30 | 1.35x / 0.85x | ADS spread tightens 65% vs hip |
| Handgun | 28 / 48 | 360 RPM semi | 12 | 1.20x / 0.98x | 0.22s draw, 1.15x move held |
| Machine gun | 22 / 33 | 720 RPM auto | 75 | 1.25x / 0.65x | reverse bloom: spread tightens as you hold fire; 0.82x move held |
| Frag grenade | 115 center → 35 edge | — | 2 carried | — | 5.5m radius, 1.8s fuse after first bounce, dotted arc while held, self-damage 0.35x (grenade-jump!) |
| Knife (melee) | 65 front / 150 back | 0.65s recovery | — | — | 1.8m magnetic lunge inside a 25° cone |

ADS works in both cameras: FPS sights down the gun, TPS tightens
over the shoulder. The shot ray always originates from the shared
crosshair convergence point (the FPS eye) in both modes, so shots
don't clip cover beside the reticle at windows and corners —
verified by a TPS+ADS smoke check.

Recorded for later builds (Gem, not in v0.6): battle rifle 36/58,
marksman 52/95, sniper 85/165, RPG 140 direct / 85 splash with
self-damage cap 30. Character abilities come next, before CTF:
Brick's folding card table (180 HP, destructible) and Mags'
Percussive Maintenance wrench (dual-mode melee/repair, 8s
cooldown).

## What the greybox covers

- **Suburbia Cul-de-Sac-ocalypse arena (v0.4 rework, ~156m island):**
  one floating island over the void, cross streets plus a ring road
  so routes loop instead of running back and forth on a T. Alleys
  and side yards between houses, a back route along the north edge,
  cover everywhere: crate stacks, low walls, greybox cars, chunky
  picket fences, yard flamingos.
- **8 enterable houses:** open doorways front and back (through-
  routes), 6 window openings per house at shooting height (sill
  1.0m — shoot over it standing, covered crouched), a divided
  interior with two rooms and cover to duck around, flat roofs
  with parapets, exterior roof stairs on 4 of them, TV antennas.
- **Enterable strip mall:** three open shopfronts, divided
  interior with counters, back door, coral awning and roof sign.
- **Bottomless pits (4):** gaps breaking the north, east, and south
  roads and the west ring, each crossed by one narrow plank
  bridge. Falling in — or off the island edge — is death and a
  respawn, for players and bots alike.
- **Bots (5):** Mags/Brick character models with BOT-n name tags
  and live HP. They roam the streets and through house interiors on a
  waypoint graph, and when they see you they strafe at range and
  burst-fire with human-ish inaccuracy and reaction delay. Bots 2
  and 4 carry machine guns (22/33, longer bursts, orange tracers);
  the rest carry rifles (24/38). Death flops them
  over with a "DOWN!" and they respawn after 4s. Count is the
  `BOT_COUNT` constant in `scripts/bots.gd`.
- **Shooting feedback:** fat fading tracer (color/width per gun),
  muzzle flash, gun kick, synthesized per-gun cracks, impact
  puffs, damage numbers, bigger hit marker (gold on headshots),
  red hurt flash, victim model flash, explosion shake + KA-BOOM.
- **Trampolines (3):** bounce pads that launch you ~7.8m up with a
  horizontal boost in your input direction — enough to clear roofs.
- **Storm drains (2 pairs):** hop in with E or by crouch-sliding in;
  a 0.45s panel-wipe transition pops you out the paired drain with a
  forward impulse and a little upward pop. 2s cooldown per pair.
- **Shooting targets (3):** coral boards near the cul-de-sac. Shoot
  one and it tips over with a "THWACK!", then pops back up.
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
| SPRINT_SPEED | 11.0 | m/s (~1.7x walk, L3 run) |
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

### Weapons (`scripts/weapon.gd` WEAPONS table)

Per-weapon: damage body/head, interval (RPM), mag, reload, auto/
semi, move-speed multiplier, draw time, kick, hip spread, tracer
color/width, sound, ADS zoom / ADS move multiplier / ADS spread
multiplier. Numbers are Gem's retune — see the Weapons table
above. Grenade constants: `scripts/grenade.gd` (fuse 1.8s after
first bounce, bounce 0.45) and `scripts/net.gd`
(EXPLOSION_RADIUS 5.5, DAMAGE 115→35, SELF_MULT 0.35). Melee:
`scripts/player.gd` (65/150, 0.65s cooldown, 1.8m magnet lunge,
25° cone). ADS camera: `scripts/player.gd` (TPS back/right/up
2.2/0.85/0.5 aimed vs 3.4/0.7/0.55 hip, sensitivity x0.55).

### Bots (`scripts/bot.gd`, `scripts/bots.gd`)

| Constant | Default | What it does |
|---|---|---|
| BOT_COUNT | 5 | bots in solo and in every multiplayer room |
| DAMAGE_BODY / DAMAGE_HEAD | 24 / 38 rifle, 22 / 33 MG (bots 2+4) | Gem's numbers |
| SIGHT_RANGE / FIRE_RANGE | 60 / 55 | m — spot you / open fire |
| REACTION_TIME | 0.45 | s before the first burst after spotting you |
| BURST_MIN..MAX / BURST_INTERVAL | 4–7 / 0.14s | burst length and bot fire rate |
| SPREAD_DEGREES | 2.1 | aim cone half-angle — human, not aimbot |
| PREFERRED_RANGE | 16 | m — strafe orbit distance |
| RESPAWN_TIME | 4.0 | s from death (or pit fall) to respawn |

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
| `scripts/character.gd` | Brick & Mags models: procedural primitives, limb-pivot animation (idle/run/aim/flop), hit flash |
| `concept-art/` | Ben's concept sheets: Brick/Mags turnarounds, roster, arena poster, environment study |
| `scripts/weapon.gd` | Arsenal: AR/handgun/MG viewmodels, fire, tracers, reload, grenade count |
| `scripts/pad_config.gd` | Gamepad bindings (any action → any button/axis), all-axes/all-pads polling, trigger + stick calibration, live snapshot, persistence |
| `scripts/controls_screen.gd` | CONTROLS screen: pad diagram, live input table, FIND MY TRIGGERS, remap capture, guided calibration |
| `scripts/grenade.gd` | Thrown grenade: ballistics, bounce, fuse-after-bounce, KA-BOOM |
| `scripts/pickup.gd` / `scripts/pickups.gd` | Arena pickups: MG + grenade refills, respawn, MP sync via Net |
| `scripts/touch_controls.gd` | Touch layer: virtual stick, drag-look, action buttons |
| `scripts/touch_button.gd` | Button that answers real screen touches (mouse emulation is off) |
| `scripts/map_builder.gd` | Builds the arena at runtime + bot waypoint graph |
| `scripts/bot.gd` | Bot fighter: AI (roam/engage/strafe/burst), puppet mode |
| `scripts/bots.gd` | Bot manager: spawn, host simulation, client puppets, pathfinding |
| `scripts/sfx.gd` | Synthesized sounds per gun + melee/explosion/pickup (no audio assets) |
| `scripts/trampoline.gd` | Trampoline bounce |
| `scripts/storm_drain.gd` | Drain teleport pairs |
| `scripts/target.gd` | Shooting targets that tip over |
| `scripts/hud.gd` | Crosshair, HP, ammo, mode, speed, help, fade, PLAY ONLINE button |
| `scripts/lobby.gd` | Multiplayer lobby overlay: name, host/join, roster, leave |
| `scripts/net.gd` | Multiplayer session: roster, spawn, damage, respawn |
| `scripts/relay_peer.gd` | MultiplayerPeerExtension wrapping one WebSocketPeer to the relay |
| `scripts/mp_test.gd` | Two-client multiplayer proof test (headless, against the live relay) |
| `relay/worker.js` | Cloudflare Worker + Durable Object room relay (excluded from the APK) |
| `scripts/smoke_test.gd` | Headless smoke test (see below) |
| `shaders/toon.gdshader` | Halftone toon shader |
| `shaders/outline.gdshader` | Inverted-hull outline shader |
| `export_presets.cfg` | Android export preset (APK, package `com.timberpocket.friendlyfire`) |
| `friendly-fire-release.keystore` | **Release signing key — never lose this, never share it.** Same key signs every version so updates install over the old one. Passwords in `keystore.properties` (mode 600). Note: this JDK's keytool stores the key under the *store* password, so both passwords in the file are the same value. |
| `Friendly-Fire-Brimstone-v0.6.1.apk` | Signed v0.6.1 APK (also on GitHub release v0.6.1) |

## Verification (this machine, Godot 4.3 headless + Xvfb)

- All 9 scripts pass `--check-only`: 0 errors.
- Headless editor import: clean, exit 0.
- Headless run of the main scene, 300 frames: 0 script errors.
- Xvfb run of the main scene, 300 frames: 0 script errors (the one
  log error is ALSA finding no sound card in this VM; Godot falls
  back to the dummy audio driver — not a build issue).
- Headless smoke test (`godot --headless -s
  res://scripts/smoke_test.gd`): loads the scene and exercises fire
  (ammo 30 → 29 through the shared "fire" action), reload, the
  touch-stick move actions (wish dir (0,0,-1), moving forward),
  right-stick look (yaw changes), FPS→TPS toggle, crouch, trampoline
  bounce (velocity.y = 18.5 exactly), and a storm-drain teleport
  (exits at the paired drain, moving forward). PASS, 0 script errors.
- The "Parameter m is null" dummy-renderer noise in headless logs
  also appears in the SS Miller baseline — not a build bug.
- Android export: Godot 4.3 export templates had to be downloaded
  (official 4.3-stable .tpz, ~1.07 GB) — this VM had none installed.
  The export also needed `rendering/textures/vram_compression/
  import_etc2_astc=true` in `project.godot`; without it the Android
  export fails with a blank "configuration errors" message (Godot's
  own validation quirk — no error text is printed for that check).
- APK verified: `apksigner verify` passes (v1/v2/v3 schemes, 1
  signer); `aapt dump badging` shows package
  `com.timberpocket.friendlyfire`, versionCode 2, versionName 0.2,
  min SDK 21, target SDK 34, launchable activity
  `com.godot.game.GodotApp`. APK is 45,493,672 bytes, sha256
  `8e50b0d4133e5367409e3fed13a3a12feda8756e6ee3f0f123ff8ab1e12d16f7`.

### v0.3 multiplayer verification

- All 13 scripts pass `--check-only`: 0 errors.
- Headless editor import: clean, exit 0. Headless run of the main
  scene, 300 frames: 0 script errors. Xvfb run, 300 frames: 0 script
  errors (ALSA no-sound-card noise only, same as above).
- Solo smoke test still passes — solo play is unregressed from v0.2.
- **Two headless Godot clients against the deployed relay: PASS,
  twice.** Host created a room, client joined by code, roster reached
  2 on both sides with names registered, remote player nodes visible,
  movement synced both ways, host fired and client HP dropped 100 → 76
  on both sides (host-authoritative damage). Caveat: this VM's egress
  is intercepted and Godot can't use the egress proxy, so the test
  clients reached the real deployed relay through a local
  TLS-terminating forwarder — the relay, Durable Object, protocol, and
  netcode exercised were the real deployed ones; only the last network
  hop differed. Direct wss from a real phone is the standard path but
  has not been exercised yet.
- Architecture note: `WebSocketMultiplayerPeer.create_server()` binds
  a listening port, which can't work through a relay for phones behind
  NAT. The peer is a `MultiplayerPeerExtension` wrapping one
  `WebSocketPeer` to the relay instead — same topology (host = peer 1,
  Durable Object forwards packets), different peer class.
- APK v0.3 verified: `apksigner verify` passes (v1/v2/v3, 1 signer);
  `aapt dump badging` shows versionCode 3, versionName 0.3,
  `android.permission.INTERNET`, native-code arm64-v8a + armeabi-v7a,
  no split attributes; `zipalign -c` clean; relay sources excluded
  from the APK. APK is 45,531,126 bytes, sha256
  `d75c4ef70f0c48b740aa0f299f1ea5afc05a0b16a5fb3fac046aea97750c581e`.

### v0.4 bots + arena verification

- All 16 scripts pass `--check-only`: 0 errors. Headless editor
  import clean. Headless run 300 frames: 0 script errors. Xvfb run
  300 frames: 0 script errors (audio-device noise only).
- Extended smoke test (`scripts/smoke_test.gd`, now asserting with
  PASS/FAIL): 5 bots spawn and roam (max moved >11m), waypoint
  graph has 111 nodes, muzzle flash shows while firing, shooting a
  bot through the touch fire action drops its HP, bot dies and
  respawns at full HP, tip-over target falls, player walks through
  a house doorway into the interior, a bot paths through doorways
  into room B of a house, pit fall kills and respawns the player,
  and an unreachable relay surfaces a plain-words lobby error and
  returns to solo. PASS, all checks green.
- **Multiplayer regression: two headless clients against the
  deployed relay PASS (multiple runs)** — roster 2, movement sync
  both ways, host-authoritative damage 100 → 76, and 5 bots present
  on both sides (host simulates, client puppets). Caveat: through
  this VM's egress forwarder the connection drops intermittently
  (~1 in 3 runs) — the same drops reproduce on the unmodified v0.3
  code through the same forwarder, so it is the test path, not the
  game. Direct wss from a real phone remains the unproven hop.
- APK v0.4 verified: `apksigner verify` passes (v1/v2/v3, 1 signer,
  same key as v0.2/v0.3); `aapt dump badging` shows versionCode 4,
  versionName 0.4, INTERNET permission, native-code arm64-v8a +
  armeabi-v7a, no split attributes; `zipalign -c` clean; relay
  sources excluded. APK is 45,576,607 bytes, sha256
  `5f950268a675b1f5a895971d12281503941b2149039af837aca63386ed2c441b`.

### v0.4.1 input-hotfix verification

- All 17 scripts pass `--check-only`: 0 errors. Headless editor
  import clean. Headless run 300 frames: 0 script errors. Xvfb run
  300 frames: 0 script errors.
- Extended smoke test PASS (36 checks), including the new input
  checks: every joypad binding in the InputMap is device=-1, fire
  has the R3 fallback, a simulated screen touch on the FIRE button
  presses the fire action (and releasing releases it), R3 on
  joypad device 7 fires, a simulated touch on HOST ROOM initiates
  hosting, gamepad A on the focused HOST ROOM initiates hosting,
  gamepad B closes the lobby, and the input debug readout is live.
- **Multiplayer regression: two headless clients against the
  deployed relay PASS** — roster 2, movement sync both ways,
  host-authoritative damage 100 → 76, 5 bots both sides (same
  egress-forwarder caveat as v0.3/v0.4; relay and netcode are the
  real deployed ones).
- APK v0.4.1 verified: `apksigner verify` passes (v1/v2/v3, 1
  signer, same key as v0.2–v0.4); `aapt dump badging` shows
  versionCode 5, versionName 0.4.1, INTERNET permission,
  native-code arm64-v8a + armeabi-v7a, no split attributes;
  `zipalign -c` clean; relay sources excluded. APK is 45,589,054
  bytes, sha256
  `372f1aa0b7d110f046bbede398a4a7c057d28b1b3c1830152e132f951da6c53d`.

### v0.5 character-model verification

- All 18 scripts pass `--check-only`: 0 errors. Headless editor
  import clean. Headless run 300 frames: 0 script errors. Xvfb
  run 300 frames: 0 script errors (audio-device noise only).
- Extended smoke test PASS (40 checks), including the new model
  checks: local player model is Brick, Brick holds a rifle, bots
  wear Mags/Brick models in a mix — plus all v0.4/v0.4.1 checks
  (bots roam/fight/die/respawn, shooting via the fire action,
  doorway pathing, pit respawn, lobby hosting initiation, input
  bindings).
- **Multiplayer regression: two headless clients against the
  deployed relay PASS both sides** — roster 2, movement sync,
  host-authoritative damage, 5 bots both sides (same
  egress-forwarder caveat as v0.3/v0.4; relay and netcode are the
  real deployed ones).
- Xvfb screenshots captured Brick (player, TPS aim pose) and
  Mags/Brick bots in the arena: helmet/glasses/tie/vest/backpack
  and apron/goggles/mech arm all read at gameplay distance.
- APK v0.5 verified: `apksigner verify` passes (v1/v2/v3, 1
  signer, same key as v0.2–v0.4.1); `aapt dump badging` shows
  versionCode 6, versionName 0.5, INTERNET permission, native-code
  arm64-v8a + armeabi-v7a, no split attributes; `zipalign -c`
  clean; relay sources and concept art excluded from the APK.
  APK is 45,601,568 bytes, sha256
  `c6273519c6f7b11cb8294d4ffe5c43efa0d40e18ac48734ea48d277065fbb28f`.

### v0.6 trigger/ADS/weapons/controls verification

- All 23 scripts pass `--check-only`: 0 errors. Headless run of
  the main scene, 300 frames: 0 script errors. Xvfb run, 300
  frames: 0 script errors (ALSA no-sound-card noise only).
- Extended smoke test PASS (84 checks), including the new v0.6
  checks: R3 presses melee not fire; trigger calibration state
  machine for rest-0, rest--1, and inverted rest-+1 pads (press +
  unlatch each); ADS amount rises on hold and releases; a TPS+ADS
  shot hits a bot (shared crosshair convergence in both cameras);
  handgun and machine-gun shots damage bots; MG pickup grants +
  auto-draws + consumes; melee front 65 / backstab 150 kills;
  grenade hold shows the dotted arc, release throws and consumes,
  grenade explodes after bounce + 1.8s fuse; explosion center 115
  kills a bot and self-damage is reduced (~40); grenade pickup
  refills; sprint reaches ~11 m/s; touch FIRE slide-off release
  unlatches; controls screen opens with gameplay locked and pad
  synthesis suspended; remap capture binds melee to Triangle and
  swaps camera onto R3 with the InputMap rebuilt; bindings
  save/load round-trip; reset restores Ben's layout; stick
  calibration math on synthetic samples (offset center + 0.8
  reach → rest reads ~0, full deflection reads ~1) — plus all
  v0.4/v0.4.1/v0.5 checks (bots, doorway pathing, pit respawn,
  lobby hosting, models).
- **Multiplayer regression: two headless clients against the
  deployed relay PASS both sides** — roster 2, movement sync both
  ways (12.5m / 9.1m), host-authoritative damage 100 → 76, 5 bots
  both sides. Same egress-forwarder caveat as before (relay, DO,
  protocol, netcode are the real deployed ones; only the last hop
  differs). Forwarder note: pin its TLS to 1.2 — Godot's mbedtls
  drops the connection with an invalid-record error (-0x6c00) on
  OpenSSL TLS 1.3 post-handshake records.
- Xvfb screenshots verified FPS ADS sight alignment, TPS ADS
  over-shoulder framing, grenade arc dots, and the CONTROLS /
  calibration screens at 1280x720.
- APK v0.6 verified: `apksigner verify` passes (v1/v2/v3, 1
  signer, same key as v0.2–v0.5); `aapt dump badging` shows
  versionCode 7, versionName 0.6, INTERNET permission, native-code
  arm64-v8a + armeabi-v7a, no split attributes; `zipalign -c`
  clean; relay sources and concept art excluded. APK is
  45,680,157 bytes, sha256
  `ff8b399c6266b8a438372b9ace3e471f793945d36c7ff12781aae45d160f4aae`.

### v0.6.1 trigger-net verification

- All 23 scripts pass `--check-only`: 0 errors. Headless editor
  import clean. Headless run 300 frames, 0 script errors. Xvfb
  run, 300 frames, 0 script errors (ALSA noise only).
- Extended smoke test PASS (95 checks), including the new
  v0.6.1 checks: capture candidate catches a pull on unusual
  axis 2 and a press on unusual button 17 from synthetic pad
  data (and ignores a baseline-held button + drift); live input
  table lines carry axis values and held buttons from a
  synthetic snapshot; button 17 binds through the real capture
  path; SHOOT bound to axis 2 fires the fire action on pull and
  unlatches on release; SHOULDER LAYOUT puts shoot/ads/grenade/
  interact on R1/L1/d-pad-up/d-pad-down in bindings and InputMap;
  reset restores trigger SHOOT — plus all prior checks.
- Xvfb screenshots verified the CONTROLS diagram and LIVE INPUT
  table (stub pad snapshot: axes 0–11 values/bars/hot highlight,
  buttons 0–20 chips lit) at 1280x720, seven bottom buttons fit.
- **Multiplayer regression: two headless clients against the
  deployed relay PASS both sides** — roster 2, movement sync
  both ways (12.4m / 23.3m), host-authoritative damage 100 → 76,
  5 bots both sides (same egress-forwarder caveat as v0.6; relay
  and netcode are the real deployed ones).
- APK v0.6.1 verified: `apksigner verify` passes (v1/v2/v3, 1
  signer, same key as v0.2–v0.6); `aapt dump badging` shows
  versionCode 8, versionName 0.6.1, INTERNET permission,
  native-code arm64-v8a + armeabi-v7a, no split attributes;
  `zipalign -c` clean; relay sources and concept art excluded.
  APK is 45,688,349 bytes, sha256
  `2a9a63d3cc29a8e907a651066fe84aa008a36cb3b4e3770952ec2546be7e9537`.

## Honest gaps

- **Ben's pad triggers vs the game**: v0.5 R2 didn't shoot; v0.6
  (trigger calibration, Ben's layout, remap screen) still didn't
  register R2/L2 on his pad, though the pad verifies in a
  gamepad checker and works everywhere else on his phone.
  v0.6.1 polls every axis/button on every pad and adds FIND MY
  TRIGGERS + the LIVE INPUT table + SHOULDER LAYOUT fallback,
  but **it has not run on his actual pad yet** — if his triggers
  reach Godot in any form, FIND MY TRIGGERS binds them; if the
  LIVE INPUT table shows nothing moving on a pull, the triggers
  never reach the game and SHOULDER LAYOUT is the answer. ADS
  feel, weapon balance, grenade arc, and calibration flow are
  likewise his verdict to give.
- Remap capture binds Circle/B like any other button (it does not
  cancel capture — tap the screen, Esc, or wait out the 10s timer
  to cancel), because B is a legitimate binding (crouch default).
  Controls-screen navigation itself always uses standard-schema
  d-pad/Cross/Circle, even after remapping gameplay actions.
- Explosion damage numbers show on the host/solo side; clients see
  the KA-BOOM, HP change, and knockback but no per-victim number.
  Pickup grants are optimistic on the taker's client (host
  confirms availability); two players grabbing the same pickup in
  the same instant could both get it — friends-game acceptable.
- **HOST ROOM on Ben's phone**: v0.3 failed silently, v0.4 made
  failures readable (connecting state, 12s timeout, plain-words
  errors, CANCEL) — but the tap/press itself never reached the
  button (dead touch buttons / lobby A with no joypad binding),
  which v0.4.1 fixes. Direct wss from his phone to the relay is
  still unexercised; if hosting still fails, the lobby error and
  the HUD input readout will name why.
- Not run on real Windows or in Ben's Godot 4.7 copy; mouse feel,
  real input, and version opening are unproven until the Sarah PC test.
- No real mouse/keyboard input was exercised here — firing, camera
  switching, crouching, and the drain were verified by the headless
  smoke test calling the same code paths input would call.
- The arena island is ~156m across, not the concept's ~400m map.
  Houses are greybox shells (no furniture beyond cover, no doors
  that open/close, flat roofs instead of the concept's Googie
  shapes) — spaces to fight through, not finished interiors.
- Bots are simple: no jumping, no trampolines/drains, no roof
  play, and they path on the waypoint graph rather than true
  navmesh. They can still wedge briefly on cover before the
  stuck-recovery reroutes them.
- Brick and Mags are modeled; Vex, Brenda, and Barnaby are not
  yet, and there is no character select (everyone is Brick, bots
  mix Mags/Brick). No abilities, second map, or CTF/dog-tag
  modes yet. Their design numbers are recorded above so they
  are ready when those pieces get built.
- Character animation is procedural limb-pivot posing, not
  skeletal/mocap: run/idle/aim/flop read clearly, but there are
  no reload or hit-react animations beyond the white flash, and
  Mags' mech arm does not articulate its fingers.
- The TPS camera pulls in when a wall is behind you, but there is no
  full collision-aware boom yet — in tight corners the camera can
  still clip a roof edge.
- Multiplayer is proven between two headless clients through the live
  relay, but **not yet on real phones**: direct wss from a phone to
  Cloudflare, mobile-data latency, and two-human feel are unmeasured.
- The host must stay connected — if the host leaves, the room closes
  for everyone. No host migration yet.
- Movement is client-authoritative and hits are shooter-reported (the
  host validates damage), so a modified client could cheat. Fine for
  friends with a room code; not cheat-proof.
- The cul-de-sac shooting targets are local-only per client, not
  synchronized between players.
- Firebase profiles / XP / items / friends are queued after this
  build. Nothing account-based is in v0.6.
