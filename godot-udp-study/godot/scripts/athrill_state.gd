extends Node

# Athrill3の液晶の画像をVNCで受け取り、EV3RTアプリの状態名を読み取る。

signal state_changed(state: String)
# 液晶の画像が届いた。
signal image_updated

const DEFAULT_VNC_PORT := 5901
const POLL_INTERVAL := 0.05
const RETRY_INTERVAL := 1.0
const LCD_SIZE := Vector2i(178, 128)
# 状態名は、msg_f()が3行目（1行は20ドット）に描く。
const STATE_ROW := 40
const STATE_ROW_HEIGHT := 20
# 状態名の行の画像を、上からこの順に並べたもの。文字を変えたときは作り直す。
const STATE_IMAGES: Texture2D = preload("res://assets/lcd_states.png")
const STATE_NAMES: Array[String] = [
	"P_INIT",
	"P_WAIT_FOR_LOADING",
	"P_TRANSPORTING",
	"P_TIMEDOUT",
	"P_CARGO_SHIFTING",
	"P_WAIT_FOR_UNLOADING",
	"P_RETURNING",
	"P_ARRIVED",
]
# 見えている黒い点が、文字全体のこの割合に満たない画像は使わない。
const MIN_VISIBLE_RATIO := 0.5

# 荷物を載せる・下ろす操作と、最初の位置へ戻す操作を受け付ける状態。
# 空文字は、状態を読み取れない場合。
const LOAD_STATES: Array[String] = [
	"",
	"P_WAIT_FOR_LOADING",
	"P_TIMEDOUT",
	"P_CARGO_SHIFTING",
]
const UNLOAD_STATES: Array[String] = [
	"",
	"P_TRANSPORTING",
	"P_WAIT_FOR_UNLOADING",
]
const RESET_STATES: Array[String] = ["", "P_ARRIVED"]

var current_state := ""
var lcd := PackedByteArray()
var lcd_texture: ImageTexture
var state_pixels := PackedByteArray()
var state_dots := PackedInt32Array()
var vnc := StreamPeerTCP.new()
var vnc_port := DEFAULT_VNC_PORT
# 受信の手順。それぞれ、必要なバイト数がそろったら次へ進む。
enum Step { VERSION, SECURITY, RESULT, SERVER_INIT, SERVER_NAME, IDLE, HEADER, RECT, PIXELS }
var step := Step.VERSION
var rects_left := 0
var rect := Rect2i()
var poll_elapsed := 0.0
var retry_elapsed := RETRY_INTERVAL


func _ready() -> void:
	var port_text := OS.get_environment("EV3RT_VNC_PORT")
	if not port_text.is_empty():
		vnc_port = int(port_text)
	lcd.resize(LCD_SIZE.x * LCD_SIZE.y)
	lcd.fill(255)
	lcd_texture = ImageTexture.create_from_image(lcd_image())

	var images := STATE_IMAGES.get_image()
	images.decompress()
	images.convert(Image.FORMAT_L8)
	state_pixels = images.get_data()
	var size := STATE_ROW_HEIGHT * LCD_SIZE.x
	for index in range(STATE_NAMES.size()):
		var row := state_pixels.slice(index * size, (index + 1) * size)
		state_dots.append(size - row.count(255))


func _process(delta: float) -> void:
	vnc.poll()
	match vnc.get_status():
		StreamPeerTCP.STATUS_CONNECTED:
			poll_elapsed += delta
			while receive_step():
				pass
		StreamPeerTCP.STATUS_CONNECTING:
			pass
		_:
			retry_elapsed += delta
			if retry_elapsed < RETRY_INTERVAL:
				return
			retry_elapsed = 0.0
			change_state("")
			vnc.disconnect_from_host()
			vnc = StreamPeerTCP.new()
			step = Step.VERSION
			vnc.connect_to_host("127.0.0.1", vnc_port)


func accepts_load() -> bool:
	return current_state in LOAD_STATES


func accepts_unload() -> bool:
	return current_state in UNLOAD_STATES


func accepts_reset() -> bool:
	return current_state in RESET_STATES


# 受信の手順を1つ進める。バイトが足りないときはfalseを返す。
func receive_step() -> bool:
	match step:
		Step.VERSION:
			if vnc.get_available_bytes() < 12:
				return false
			vnc.big_endian = true
			vnc.get_data(12)
			vnc.put_data("RFB 003.008\n".to_ascii_buffer())
			step = Step.SECURITY
		Step.SECURITY:
			if vnc.get_available_bytes() < 2:
				return false
			vnc.get_data(vnc.get_u8())
			vnc.put_u8(1)
			step = Step.RESULT
		Step.RESULT:
			if vnc.get_available_bytes() < 4:
				return false
			vnc.get_u32()
			vnc.put_u8(1)
			step = Step.SERVER_INIT
		Step.SERVER_INIT:
			if vnc.get_available_bytes() < 24:
				return false
			var width := vnc.get_u16()
			var height := vnc.get_u16()
			vnc.get_data(16)
			rects_left = vnc.get_u32()
			if Vector2i(width, height) != LCD_SIZE:
				push_error("DEVICE_CONFIG_SCREEN_SCALE must be 1")
				vnc.disconnect_from_host()
				return false
			step = Step.SERVER_NAME
		Step.SERVER_NAME:
			if vnc.get_available_bytes() < rects_left:
				return false
			vnc.get_data(rects_left)
			# 1画素を1バイトにする（赤3、緑3、青2ビット）。
			vnc.put_data(PackedByteArray([
				0, 0, 0, 0, 8, 8, 0, 1, 0, 7, 0, 7, 0, 3, 5, 2, 0, 0, 0, 0
			]))
			request_screen(false)
		Step.IDLE:
			if poll_elapsed < POLL_INTERVAL:
				return false
			request_screen(true)
		Step.HEADER:
			if vnc.get_available_bytes() < 4:
				return false
			vnc.get_u16()
			rects_left = vnc.get_u16()
			step = Step.RECT
		Step.RECT:
			if rects_left == 0:
				update_lcd()
				step = Step.IDLE
				return true
			if vnc.get_available_bytes() < 12:
				return false
			rect.position.x = vnc.get_u16()
			rect.position.y = vnc.get_u16()
			rect.size.x = vnc.get_u16()
			rect.size.y = vnc.get_u16()
			vnc.get_u32()
			step = Step.PIXELS
		Step.PIXELS:
			if vnc.get_available_bytes() < rect.get_area():
				return false
			for y in range(rect.position.y, rect.end.y):
				var row: PackedByteArray = vnc.get_data(rect.size.x)[1]
				for x in range(rect.size.x):
					lcd[y * LCD_SIZE.x + rect.position.x + x] = row[x]
			rects_left -= 1
			step = Step.RECT
	return true


func request_screen(incremental: bool) -> void:
	poll_elapsed = 0.0
	vnc.put_u8(3)
	vnc.put_u8(1 if incremental else 0)
	vnc.put_u16(0)
	vnc.put_u16(0)
	vnc.put_u16(LCD_SIZE.x)
	vnc.put_u16(LCD_SIZE.y)
	step = Step.HEADER


func lcd_image() -> Image:
	return Image.create_from_data(
		LCD_SIZE.x, LCD_SIZE.y, false, Image.FORMAT_L8, lcd
	)


func update_lcd() -> void:
	lcd_texture.update(lcd_image())
	image_updated.emit()
	var state := recognize_state()
	if not state.is_empty():
		change_state(state)


# アプリは50msごとに行を消して描き直すので、文字の一部が欠けた画像も届く。
# 見えている黒い点がすべて含まれる状態名を選ぶ。1つに決まらなければ空文字。
func recognize_state() -> String:
	var dark := PackedInt32Array()
	var first := STATE_ROW * LCD_SIZE.x
	for index in range(STATE_ROW_HEIGHT * LCD_SIZE.x):
		if lcd[first + index] < 128:
			dark.append(index)

	var found := ""
	for index in range(STATE_NAMES.size()):
		if dark.size() < state_dots[index] * MIN_VISIBLE_RATIO:
			continue
		var offset := index * STATE_ROW_HEIGHT * LCD_SIZE.x
		var matched := true
		for dot in dark:
			if state_pixels[offset + dot] > 127:
				matched = false
				break
		if matched:
			if not found.is_empty():
				return ""
			found = STATE_NAMES[index]
	return found


func change_state(state: String) -> void:
	if state == current_state:
		return
	current_state = state
	state_changed.emit(state)
