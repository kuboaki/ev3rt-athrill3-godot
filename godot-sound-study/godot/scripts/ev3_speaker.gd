extends AudioStreamPlayer

# プラグイン（godot_sound.c）から音の高さを受け取り、EV3のスピーカーの音を作る。
# 届いた時刻ではなくパケットの仮想時刻で音を切り替え、画面の更新の間隔で
# 音の長さが揺れないようにする。そのため、実際の音より少し遅らせて鳴らす。

const PORT := 17002
const PACKET_SIZE := 24
const VERSION := 1
const DELAY_USEC := 60000.0  # 仮想時刻からの遅れ
const MAX_DRIFT_USEC := 50000.0  # これよりずれたら時刻を合わせ直す
const MAX_TONE_DRIFT_USEC := 1000000.0  # 音の途中なら、ここまでは合わせ直さない
const LOST_MSEC := 500  # パケットが来なければ、Athrill3が止まったとみなす
const LEVEL := 0.25

var udp := PacketPeerUDP.new()
var events: Array[Vector3] = []  # x: 仮想時刻（マイクロ秒）、y: 高さ（Hz）、z: パルス幅の比
var clock := -1.0  # 次に作る音の仮想時刻（マイクロ秒）
var frequency := 0.0
var duty := 0.0
var phase := 0.0
var last_received := 0


func _ready() -> void:
	var generator := AudioStreamGenerator.new()
	generator.mix_rate = AudioServer.get_mix_rate()
	generator.buffer_length = 0.05
	stream = generator
	if udp.bind(PORT, "127.0.0.1") != OK:
		push_error("音のポート %d を使えません" % PORT)
	play()


func _process(_delta: float) -> void:
	receive()
	if Time.get_ticks_msec() - last_received > LOST_MSEC:
		events.clear()
		frequency = 0.0
		clock = -1.0
	fill()


func receive() -> void:
	while udp.get_available_packet_count() > 0:
		var packet := udp.get_packet()
		if (
			packet.size() != PACKET_SIZE
			or packet.slice(0, 4).get_string_from_ascii() != "E3SD"
			or packet.decode_u32(4) != VERSION
		):
			continue
		var time := float(packet.decode_u64(8))
		events.append(Vector3(time, packet.decode_float(16), packet.decode_float(20)))
		adjust_clock(time - DELAY_USEC)
		last_received = Time.get_ticks_msec()


# Athrill3は、少し止まってから急いで追いつくことがある。音の途中で時刻を変えると
# 音が欠けたり伸びたりするので、無音のときに合わせる。
func adjust_clock(target: float) -> void:
	var silent := frequency == 0.0 and events.all(func(e: Vector3) -> bool: return e.y == 0.0)
	var limit := MAX_DRIFT_USEC if silent else MAX_TONE_DRIFT_USEC
	if clock < 0.0 or absf(target - clock) > limit:
		clock = target


func fill() -> void:
	var playback := get_stream_playback() as AudioStreamGeneratorPlayback
	if playback == null:
		return
	var rate: float = (stream as AudioStreamGenerator).mix_rate
	var frames := PackedVector2Array()
	frames.resize(playback.get_frames_available())
	for i in frames.size():
		while not events.is_empty() and events[0].x <= clock:
			var event: Vector3 = events.pop_front()
			frequency = event.y
			duty = event.z
		if clock >= 0.0:
			clock += 1e6 / rate
		var value := 0.0
		if frequency > 0.0:
			# 1サンプルの間にパルスが出ていた割合から、平均（無音の位置）を引く。
			var step := frequency / rate
			value = (pulse_area(phase + step) - pulse_area(phase)) / step - duty
			phase = fmod(phase + step, 1.0)
		frames[i] = Vector2.ONE * value * LEVEL
	playback.push_buffer(frames)


# 0からxまでの間に、パルスが出ていた長さ（周期を1とする）。
func pulse_area(x: float) -> float:
	return floorf(x) * duty + minf(x - floorf(x), duty)
