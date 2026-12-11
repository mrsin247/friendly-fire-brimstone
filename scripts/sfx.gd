extends RefCounted
## Tiny synthesized sound effects (v0.4) — no audio assets in the
## greybox, so the rifle crack is generated in code: a short noise
## burst with a fast pitch drop and exponential decay. Hearing the
## shot is half the shooting feedback on a phone.

static var _shot: AudioStreamWAV = null


static func shot_stream() -> AudioStreamWAV:
	if _shot != null:
		return _shot
	var rate := 22050
	var frames := int(rate * 0.14)
	var data := PackedByteArray()
	data.resize(frames * 2) # 16-bit mono
	var rng := RandomNumberGenerator.new()
	rng.seed = 12345
	var phase := 0.0
	for i in frames:
		var t := float(i) / rate
		var decay := exp(-t * 38.0)
		# Body: pitch-dropping thump. Crack: filtered-ish noise.
		var freq := lerpf(160.0, 55.0, clampf(t / 0.14, 0.0, 1.0))
		phase += TAU * freq / rate
		var body := sin(phase) * 0.7
		var noise := rng.randf_range(-1.0, 1.0) * exp(-t * 90.0)
		var sample := clampf((body + noise) * decay, -1.0, 1.0)
		data.encode_s16(i * 2, int(sample * 32767.0 * 0.8))
	_shot = AudioStreamWAV.new()
	_shot.format = AudioStreamWAV.FORMAT_16_BITS
	_shot.mix_rate = rate
	_shot.stereo = false
	_shot.data = data
	return _shot
