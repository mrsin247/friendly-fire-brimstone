extends RefCounted
## Tiny synthesized sound effects — no audio assets in the game, so
## every sound is generated in code. v0.4 had the rifle crack; v0.6
## adds per-weapon shots (handgun snap, machine-gun thump), a melee
## whoosh, a grenade explosion, and pickup/swap blips. Hearing the
## shot is half the shooting feedback on a phone.

static var _cache: Dictionary = {}


static func stream(kind: String) -> AudioStreamWAV:
	if _cache.has(kind):
		return _cache[kind]
	var s: AudioStreamWAV
	match kind:
		"handgun":
			s = _shot(0.10, 240.0, 90.0, 55.0, 130.0)
		"mg":
			s = _shot(0.17, 120.0, 42.0, 30.0, 60.0)
		"melee":
			s = _whoosh()
		"explosion":
			s = _explosion()
		"pickup":
			s = _blip(660.0, 990.0, 0.16)
		"swap":
			s = _blip(440.0, 330.0, 0.07)
		_: # "ar" and anything unknown
			s = _shot(0.14, 160.0, 55.0, 38.0, 90.0)
	_cache[kind] = s
	return s


static func shot_stream() -> AudioStreamWAV:
	return stream("ar")


static func _make(data: PackedByteArray, rate: int) -> AudioStreamWAV:
	var s := AudioStreamWAV.new()
	s.format = AudioStreamWAV.FORMAT_16_BITS
	s.mix_rate = rate
	s.stereo = false
	s.data = data
	return s


## Gunshot: pitch-dropping thump + noise crack, exponential decay.
static func _shot(dur: float, f0: float, f1: float,
		body_decay: float, noise_decay: float) -> AudioStreamWAV:
	var rate := 22050
	var frames := int(rate * dur)
	var data := PackedByteArray()
	data.resize(frames * 2) # 16-bit mono
	var rng := RandomNumberGenerator.new()
	rng.seed = 12345
	var phase := 0.0
	for i in frames:
		var t := float(i) / rate
		var decay := exp(-t * body_decay)
		var freq := lerpf(f0, f1, clampf(t / dur, 0.0, 1.0))
		phase += TAU * freq / rate
		var body := sin(phase) * 0.7
		var noise := rng.randf_range(-1.0, 1.0) * exp(-t * noise_decay)
		var sample := clampf((body + noise) * decay, -1.0, 1.0)
		data.encode_s16(i * 2, int(sample * 32767.0 * 0.8))
	return _make(data, rate)


## Melee swing: band-swept noise whoosh (simple one-pole lowpass
## with a rising-then-falling cutoff feel via amplitude envelope).
static func _whoosh() -> AudioStreamWAV:
	var rate := 22050
	var dur := 0.22
	var frames := int(rate * dur)
	var data := PackedByteArray()
	data.resize(frames * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 777
	var lp := 0.0
	for i in frames:
		var t := float(i) / rate
		var env := sin(PI * clampf(t / dur, 0.0, 1.0))
		var cutoff := lerpf(0.04, 0.35, env) # sweep up then back down
		lp += cutoff * (rng.randf_range(-1.0, 1.0) - lp)
		var sample := clampf(lp * env * 2.2, -1.0, 1.0)
		data.encode_s16(i * 2, int(sample * 32767.0 * 0.7))
	return _make(data, rate)


## Grenade explosion: deep sub thump + long noise rumble.
static func _explosion() -> AudioStreamWAV:
	var rate := 22050
	var dur := 0.85
	var frames := int(rate * dur)
	var data := PackedByteArray()
	data.resize(frames * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	var phase := 0.0
	var lp := 0.0
	for i in frames:
		var t := float(i) / rate
		var freq := lerpf(90.0, 32.0, clampf(t / dur, 0.0, 1.0))
		phase += TAU * freq / rate
		var body := sin(phase) * exp(-t * 5.5)
		lp += 0.12 * (rng.randf_range(-1.0, 1.0) - lp)
		var rumble := lp * exp(-t * 4.0) * 1.6
		var crack := rng.randf_range(-1.0, 1.0) * exp(-t * 60.0)
		var sample := clampf(body * 0.9 + rumble + crack * 0.6, -1.0, 1.0)
		data.encode_s16(i * 2, int(sample * 32767.0 * 0.9))
	return _make(data, rate)


## Two-tone UI blip (pickup / weapon swap).
static func _blip(f0: float, f1: float, dur: float) -> AudioStreamWAV:
	var rate := 22050
	var frames := int(rate * dur)
	var data := PackedByteArray()
	data.resize(frames * 2)
	var phase := 0.0
	for i in frames:
		var t := float(i) / rate
		var freq := f0 if t < dur * 0.5 else f1
		phase += TAU * freq / rate
		var env := 1.0 - clampf(t / dur, 0.0, 1.0)
		var sample := sin(phase) * env * 0.5
		data.encode_s16(i * 2, int(sample * 32767.0 * 0.7))
	return _make(data, rate)
