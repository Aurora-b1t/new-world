extends Node
## Sfx — 自动加载音频单例（Phase 4）：
##   - 音乐（Music 总线）：运行时合成的殖民主题循环
##   - 环境音（Ambient 总线）：雨声/海潮/高地风/雨林虫鸣（按天气、群系、昼夜切换）
##   - 音效（SFX 总线）：点击/悬停/警报/确认 + 枪声/箭矢/命中/建造
## 全部波形运行时合成，无需音频素材；音量与开关由 AppSettings 控制。

const RATE := 22050

var _streams := {}
var _pool: Array = []
var _pool_i := 0
var _ui_pool: Array = []
var _ui_pool_i := 0
var music_player: AudioStreamPlayer = null
var _music_streams := {}
var _music_scene := "peace"
var ambient_player: AudioStreamPlayer = null
var _ambient_streams := {}
var _ambient_kind := ""
var _fx_last := {}
var _music_tw: Tween = null

func _ready() -> void:
	_ensure_bus("Music")
	_ensure_bus("Ambient")
	_ensure_bus("SFX")
	_ensure_bus("UI")
	_streams["click"] = _synth_click()
	_streams["tick"] = _synth_tick()
	_streams["alert"] = _synth_alert()
	_streams["ok"] = _synth_ok()
	_streams["shot"] = _synth_shot()
	_streams["hit"] = _synth_hit()
	_streams["arrow"] = _synth_arrow()
	_streams["build"] = _synth_build()
	_streams["surgery"] = _synth_surgery()
	for i in 6:
		var p := AudioStreamPlayer.new()
		p.bus = "SFX"
		add_child(p)
		_pool.append(p)
	# 界面音效独立小池（走 UI 总线，可单独调音量）
	for i in 3:
		var up := AudioStreamPlayer.new()
		up.bus = "UI"
		add_child(up)
		_ui_pool.append(up)
	music_player = AudioStreamPlayer.new()
	music_player.bus = "Music"
	_music_streams["peace"] = _synth_music_peace()
	music_player.stream = _music_streams["peace"]
	music_player.volume_db = -6.0
	add_child(music_player)
	ambient_player = AudioStreamPlayer.new()
	ambient_player.bus = "Ambient"
	ambient_player.volume_db = -10.0
	add_child(ambient_player)
	AppSettings.changed.connect(_on_settings_changed)
	apply_audio()

func _ensure_bus(bus_name: String) -> int:
	var idx := AudioServer.get_bus_index(bus_name)
	if idx != -1:
		return idx
	idx = AudioServer.bus_count
	AudioServer.add_bus(idx)
	AudioServer.set_bus_name(idx, bus_name)
	AudioServer.set_bus_send(idx, "Master")
	return idx

## 动态 BGM：peace / night / raid / victory（切换时淡出淡入，避免硬切）
func set_music_scene(scene: String) -> void:
	if scene == _music_scene:
		return
	if not _music_streams.has(scene):
		match scene:
			"night":
				_music_streams[scene] = _synth_music_night()
			"raid":
				_music_streams[scene] = _synth_music_raid()
			"victory":
				_music_streams[scene] = _synth_music_victory()
			_:
				_music_streams[scene] = _synth_music_peace()
	_music_scene = scene
	if music_player == null or _silent() or not AppSettings.audio_music:
		if music_player != null:
			# 静音/headless 下也要真正换曲，而不是只改状态字符串
			if _music_tw != null and _music_tw.is_valid():
				_music_tw.kill()
			music_player.stream = _music_streams[scene]
		return
	# P1-21：切歌必须杀掉上一段淡入淡出，否则旧 tween 的回调会把流回滚成上一首
	if _music_tw != null and _music_tw.is_valid():
		_music_tw.kill()
	_music_tw = create_tween()
	_music_tw.tween_property(music_player, "volume_db", -40.0, 0.7)
	_music_tw.tween_callback(func() -> void:
		music_player.stream = _music_streams[scene]
		music_player.volume_db = -40.0
		music_player.play())
	_music_tw.tween_property(music_player, "volume_db", -6.0, 1.1)

func music_scene() -> String:
	return _music_scene

# ---------------------------------------------------------------- 音量/开关
func apply_audio() -> void:
	# Master 由 AppSettings 控制；这里只负责 Music/Ambient/SFX/UI 四个子总线。
	# P1-21：子总线已 send 到 Master，若这里再乘一次 audio_master 就是双重衰减
	# （主音量为 50% 时实际只剩 -12dB）。因此子总线只应用各自的相对音量。
	var music_mul: float = AppSettings.audio_music_volume if AppSettings.audio_music else 0.0
	var amb_mul: float = AppSettings.audio_ambient_volume if AppSettings.audio_ambient else 0.0
	var sfx_mul: float = AppSettings.audio_sfx_volume
	var ui_mul: float = AppSettings.audio_ui_volume if AppSettings.audio_ui else 0.0
	_set_bus_gain("Music", music_mul)
	_set_bus_gain("Ambient", amb_mul)
	_set_bus_gain("SFX", sfx_mul)
	_set_bus_gain("UI", ui_mul)
	_sync_music_playback()

func _set_bus_gain(bus_name: String, gain: float) -> void:
	var idx := AudioServer.get_bus_index(bus_name)
	if idx < 0:
		return
	AudioServer.set_bus_volume_db(idx, linear_to_db(maxf(0.0001, gain)))
	AudioServer.set_bus_mute(idx, gain <= 0.001)

func _sync_music_playback() -> void:
	if music_player == null or _silent():
		return
	var want: bool = AppSettings.audio_music and AppSettings.audio_master > 0.001
	if want and not music_player.playing:
		music_player.play()
	elif not want and music_player.playing:
		music_player.stop()

func _on_settings_changed(key: String) -> void:
	if key in ["master_volume", "music", "music_volume", "ambient", "ambient_volume", "sfx_volume"]:
		apply_audio()
		if key == "ambient" or key == "ambient_volume":
			_sync_ambient_playback()

# ---------------------------------------------------------------- 播放接口
func _silent() -> bool:
	return DisplayServer.get_name() == "headless"

func play(sfx_name: String, gain := 1.0) -> void:
	if _silent() or not _streams.has(sfx_name):
		return
	if sfx_name in ["click", "tick"] and not AppSettings.audio_ui:
		return
	var p: AudioStreamPlayer
	if sfx_name in ["click", "tick"]:
		p = _ui_pool[_ui_pool_i]
		_ui_pool_i = (_ui_pool_i + 1) % _ui_pool.size()
	else:
		p = _pool[_pool_i]
		_pool_i = (_pool_i + 1) % _pool.size()
	p.stream = _streams[sfx_name]
	p.volume_db = linear_to_db(maxf(0.0001, 0.9 * gain))
	p.play()

## 战斗/建造特效音：带节流，避免一次齐射刷爆音轨
func play_fx(kind: String, gain := 1.0) -> void:
	if _silent():
		return
	var now: int = Time.get_ticks_msec()
	var last: int = int(_fx_last.get(kind, 0))
	if now - last < 55:
		return
	_fx_last[kind] = now
	play(kind, gain)

## 根据世界状态切换环境音（天气 > 群系 > 昼夜）
func set_ambience_for(w) -> void:
	if w == null:
		return
	var kind := "jungle"
	if str(w.weather) == "rain":
		kind = "rain"
	elif str(w.biome) == "coast":
		kind = "coast"
	elif str(w.biome) == "highlands" or str(w.biome) == "volcanic":
		kind = "wind"
	elif w.is_night():
		kind = "jungle_night"
	ensure_ambient(kind)
	if _ambient_kind != kind:
		_ambient_kind = kind
		ambient_player.stream = _ambient_streams[kind]
		_sync_ambient_playback()

## 退回主菜单：停掉雨声/战鼓等局内环境音，背景音乐回到和平曲（P1-21）
func on_return_to_menu() -> void:
	_ambient_kind = ""
	if ambient_player != null:
		ambient_player.stop()
		ambient_player.stream = null
	set_music_scene("peace")

func ensure_ambient(kind: String) -> void:
	if _ambient_streams.has(kind):
		return
	match kind:
		"rain":
			_ambient_streams[kind] = _synth_rain()
		"coast":
			_ambient_streams[kind] = _synth_coast()
		"wind":
			_ambient_streams[kind] = _synth_wind()
		"jungle_night":
			_ambient_streams[kind] = _synth_jungle(true)
		_:
			_ambient_streams[kind] = _synth_jungle(false)

func _sync_ambient_playback() -> void:
	if ambient_player == null or _silent():
		return
	var want: bool = AppSettings.audio_ambient and AppSettings.audio_master > 0.001
	if want and ambient_player.stream != null and not ambient_player.playing:
		ambient_player.play()
	elif not want and ambient_player.playing:
		ambient_player.stop()

## 供测试/退出清理：停止所有播放并释放流
func shutdown() -> void:
	for p in _pool:
		p.stop()
		p.stream = null
	for up in _ui_pool:
		up.stop()
		up.stream = null
	if music_player != null:
		music_player.stop()
		music_player.stream = null
	if ambient_player != null:
		ambient_player.stop()
		ambient_player.stream = null
	_streams.clear()
	_ambient_streams.clear()
	_music_streams.clear()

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

func _noise(dur: float, gain: float, lp := 0.9) -> PackedFloat32Array:
	var n := int(RATE * dur)
	var out := PackedFloat32Array()
	out.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 12345
	var prev := 0.0
	for i in n:
		prev = prev * lp + rng.randf_range(-1.0, 1.0) * (1.0 - lp) * 3.0
		out[i] = prev * gain
	return out

func _mix_into(dst: PackedFloat32Array, src: PackedFloat32Array, at_s: float) -> void:
	var off := int(at_s * RATE)
	for i in src.size():
		var j := off + i
		if j >= 0 and j < dst.size():
			dst[j] += src[i]

func _to_wav(samples: PackedFloat32Array, loop := false) -> AudioStreamWAV:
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
	if loop:
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_begin = 0
		w.loop_end = n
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

# ---- 战斗/建造音效
func _synth_shot() -> AudioStreamWAV:
	var buf := PackedFloat32Array()
	buf.resize(int(RATE * 0.35))
	_mix_into(buf, _noise(0.25, 0.35, 0.55), 0.0)
	_mix_into(buf, _tone(90.0, 0.28, 0.35, 0.08), 0.0)
	_mix_into(buf, _tone(55.0, 0.32, 0.22, 0.12), 0.02)
	return _to_wav(buf)

func _synth_hit() -> AudioStreamWAV:
	var buf := PackedFloat32Array()
	buf.resize(int(RATE * 0.16))
	_mix_into(buf, _tone(150.0, 0.12, 0.32, 0.035), 0.0)
	_mix_into(buf, _noise(0.08, 0.18, 0.6), 0.0)
	return _to_wav(buf)

func _synth_arrow() -> AudioStreamWAV:
	var buf := PackedFloat32Array()
	buf.resize(int(RATE * 0.18))
	var n := buf.size()
	var rng := RandomNumberGenerator.new()
	rng.seed = 777
	var prev := 0.0
	for i in n:
		var t := float(i) / RATE
		prev = prev * 0.55 + rng.randf_range(-1.0, 1.0) * 0.45
		buf[i] = prev * 0.22 * exp(-t / 0.06) * (0.5 + 0.5 * sin(TAU * 900.0 * t))
	return _to_wav(buf)

func _synth_build() -> AudioStreamWAV:
	var buf := PackedFloat32Array()
	buf.resize(int(RATE * 0.22))
	_mix_into(buf, _tone(220.0, 0.09, 0.30, 0.03), 0.0)
	_mix_into(buf, _tone(180.0, 0.10, 0.26, 0.035), 0.11)
	_mix_into(buf, _noise(0.10, 0.15, 0.7), 0.0)
	return _to_wav(buf)

## 手术器械音（v2.7）：金属轻响 + 布料摩擦，音量低、不刺耳
func _synth_surgery() -> AudioStreamWAV:
	var buf := PackedFloat32Array()
	buf.resize(int(RATE * 0.30))
	_mix_into(buf, _tone(1320.0, 0.10, 0.14, 0.022), 0.0)
	_mix_into(buf, _noise(0.12, 0.09, 0.78), 0.015)
	_mix_into(buf, _tone(988.0, 0.12, 0.10, 0.030), 0.12)
	return _to_wav(buf)

# ---- 音乐：四个情景（和平/夜晚/袭击/胜利），共用低音+旋律+回声基底
func _music_base(dur: float, drone_hz: Array, drone_gain: float) -> PackedFloat32Array:
	var n := int(RATE * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	for i in n:
		var t := float(i) / RATE
		var lfo := 0.75 + 0.25 * sin(TAU * 0.07 * t)
		for k in drone_hz.size():
			buf[i] += sin(TAU * float(drone_hz[k]) * t) * drone_gain * (1.0 - float(k) * 0.3) * lfo
	return buf

func _mix_melody(buf: PackedFloat32Array, scale: Array, pattern: Array, step: float,
		gain: float, decay: float, echo := 0.22) -> void:
	for k in range(int(float(buf.size()) / RATE / step)):
		var hz: float = float(scale[int(pattern[k % pattern.size()])])
		_mix_into(buf, _tone(hz, minf(0.55, step * 0.9), gain, decay), float(k) * step)
		if k % 4 == 0:
			_mix_into(buf, _tone(hz * 0.5, minf(0.7, step * 1.2), gain * 0.45, decay * 1.6), float(k) * step)
	if echo > 0.0:
		var delay := int(RATE * 0.15)
		var src := buf.duplicate()
		for i in range(delay, buf.size()):
			buf[i] += src[i - delay] * echo

func _synth_music_peace() -> AudioStreamWAV:
	var buf := _music_base(7.2, [110.0, 164.81], 0.05)
	_mix_melody(buf, [261.63, 293.66, 329.63, 392.0, 440.0, 523.25],
		[0, 2, 4, 2, 3, 1, 4, 5, 3, 2, 0, 1], 0.6, 0.075, 0.18)
	return _to_wav(buf, true)

func _synth_music_night() -> AudioStreamWAV:
	var buf := _music_base(8.4, [82.41, 123.47], 0.06)
	# 夜晚：更慢、更稀疏、更低的五声音阶
	_mix_melody(buf, [196.0, 220.0, 261.63, 293.66, 329.63],
		[0, 2, 1, 3, 2, 4, 3, 0], 1.05, 0.055, 0.35, 0.28)
	return _to_wav(buf, true)

func _synth_music_raid() -> AudioStreamWAV:
	var dur := 6.0
	var n := int(RATE * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	# 战鼓：每 0.45s 一记低频鼓点，附急促小调固定音型
	var beat := 0.45
	for k in range(int(dur / beat)):
		var at := float(k) * beat
		_mix_into(buf, _tone(62.0, 0.28, 0.30, 0.05), at)
		_mix_into(buf, _tone(58.0, 0.22, 0.18, 0.04), at + beat * 0.5)
	_mix_melody(buf, [146.83, 174.61, 196.0, 220.0, 146.83, 174.61],
		[0, 2, 1, 3, 0, 1, 2, 4], 0.30, 0.06, 0.10, 0.10)
	return _to_wav(buf, true)

func _synth_music_victory() -> AudioStreamWAV:
	var dur := 6.0
	var n := int(RATE * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	# 大调号角：C-E-G-C 上行 + 持续和弦
	_mix_into(buf, _tone(523.25, 1.4, 0.10, 0.6), 0.0)
	_mix_into(buf, _tone(659.25, 1.4, 0.08, 0.6), 0.25)
	_mix_into(buf, _tone(783.99, 1.6, 0.08, 0.7), 0.5)
	_mix_into(buf, _tone(261.63, 4.0, 0.05, 2.0), 0.0)
	_mix_into(buf, _tone(392.0, 4.0, 0.04, 2.0), 0.0)
	_mix_melody(buf, [523.25, 659.25, 783.99, 1046.5],
		[0, 1, 2, 3, 2, 1, 2, 3], 0.5, 0.05, 0.22, 0.25)
	return _to_wav(buf, true)

# ---- 环境音
func _synth_rain() -> AudioStreamWAV:
	var dur := 4.0
	var n := int(RATE * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 999
	var lp := 0.0
	var hp := 0.0
	for i in n:
		var w := rng.randf_range(-1.0, 1.0)
		lp = lp * 0.82 + w * 0.18
		hp = lp - hp * 0.15
		buf[i] = hp * 0.28
	# 零星水滴
	for k in 40:
		var at: float = rng.randf_range(0.0, dur - 0.1)
		_mix_into(buf, _tone(rng.randf_range(1200.0, 2600.0), 0.05, 0.05, 0.008), at)
	return _to_wav(buf, true)

func _synth_wind() -> AudioStreamWAV:
	var dur := 5.0
	var n := int(RATE * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	var lp := 0.0
	for i in n:
		var t := float(i) / RATE
		lp = lp * 0.94 + rng.randf_range(-1.0, 1.0) * 0.06
		var env := 0.55 + 0.45 * sin(TAU * 0.11 * t)
		buf[i] = lp * 1.6 * env * 0.22
	return _to_wav(buf, true)

func _synth_coast() -> AudioStreamWAV:
	var dur := 5.0
	var n := int(RATE * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 2024
	var lp := 0.0
	for i in n:
		var t := float(i) / RATE
		lp = lp * 0.9 + rng.randf_range(-1.0, 1.0) * 0.1
		var wave := 0.35 + 0.65 * pow(maxf(0.0, sin(TAU * 0.09 * t)), 1.6)
		buf[i] = lp * 1.8 * wave * 0.20
	return _to_wav(buf, true)

func _synth_jungle(night: bool) -> AudioStreamWAV:
	var dur := 6.0
	var n := int(RATE * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 31337
	var lp := 0.0
	for i in n:
		lp = lp * 0.95 + rng.randf_range(-1.0, 1.0) * 0.05
		buf[i] = lp * 1.2 * (0.10 if night else 0.08)
	# 虫鸣/鸟叫：夜晚更慢更低
	var at := 0.4
	while at < dur - 0.3:
		var f0: float = rng.randf_range(1800.0, 3200.0) if not night else rng.randf_range(900.0, 1500.0)
		var chirp := _tone(f0, 0.12, 0.06, 0.03)
		_mix_into(buf, chirp, at)
		_mix_into(buf, _tone(f0 * 1.05, 0.10, 0.04, 0.03), at + 0.13)
		at += rng.randf_range(0.55, 1.5) if not night else rng.randf_range(1.2, 2.6)
	return _to_wav(buf, true)
