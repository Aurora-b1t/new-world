extends Node
## Sfx — 自动加载单例：轻量合成音效（运行时生成波形，无需音频素材）。
## click/tick 走「界面音效」开关；alert/ok 是玩法提示音（仅受主音量控制）。

const RATE := 22050

var _streams := {}
var _pool: Array = []
var _pool_i := 0

func _ready() -> void:
	_streams["click"] = _synth_click()
	_streams["tick"] = _synth_tick()
	_streams["alert"] = _synth_alert()
	_streams["ok"] = _synth_ok()
	for i in 6:
		var p := AudioStreamPlayer.new()
		p.bus = "Master"
		add_child(p)
		_pool.append(p)

func play(name: String, gain := 1.0) -> void:
	if not _streams.has(name):
		return
	if name in ["click", "tick"] and not AppSettings.audio_ui:
		return
	var p: AudioStreamPlayer = _pool[_pool_i]
	_pool_i = (_pool_i + 1) % _pool.size()
	p.stream = _streams[name]
	p.volume_db = linear_to_db(0.9 * gain)
	p.play()

# ---------------------------------------------------------------- 波形合成
func _tone(hz: float, dur: float, gain: float, decay: float) -> PackedFloat32Array:
	var n := int(RATE * dur)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var t := float(i) / RATE
		var env := exp(-t / decay)
		out[i] = sin(TAU * hz * t) * gain * env
	return out

func _mix_into(dst: PackedFloat32Array, src: PackedFloat32Array, at_s: float) -> void:
	var off := int(at_s * RATE)
	for i in src.size():
		var j := off + i
		if j >= 0 and j < dst.size():
			dst[j] += src[i]

func _to_wav(samples: PackedFloat32Array) -> AudioStreamWAV:
	var n := samples.size()
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	for i in n:
		var v := int(clampf(samples[i], -1.0, 1.0) * 32000.0)
		bytes.encode_s16(i * 2, v)
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = false
	w.data = bytes
	return w

func _synth_click() -> AudioStreamWAV:
	var buf := PackedFloat32Array()
	buf.resize(int(RATE * 0.09))
	_mix_into(buf, _tone(880.0, 0.08, 0.40, 0.018), 0.0)
	_mix_into(buf, _tone(1760.0, 0.05, 0.10, 0.008), 0.0)
	return _to_wav(buf)

func _synth_tick() -> AudioStreamWAV:
	var buf := PackedFloat32Array()
	buf.resize(int(RATE * 0.045))
	_mix_into(buf, _tone(1400.0, 0.04, 0.12, 0.007), 0.0)
	return _to_wav(buf)

func _synth_alert() -> AudioStreamWAV:
	var buf := PackedFloat32Array()
	buf.resize(int(RATE * 0.5))
	_mix_into(buf, _tone(660.0, 0.16, 0.26, 0.06), 0.0)
	_mix_into(buf, _tone(494.0, 0.20, 0.26, 0.07), 0.12)
	return _to_wav(buf)

func _synth_ok() -> AudioStreamWAV:
	var buf := PackedFloat32Array()
	buf.resize(int(RATE * 0.7))
	_mix_into(buf, _tone(523.0, 0.18, 0.20, 0.07), 0.0)
	_mix_into(buf, _tone(659.0, 0.18, 0.20, 0.07), 0.10)
	_mix_into(buf, _tone(784.0, 0.28, 0.22, 0.10), 0.20)
	return _to_wav(buf)
