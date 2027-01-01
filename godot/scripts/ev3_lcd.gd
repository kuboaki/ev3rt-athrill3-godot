extends Node

# Athrill3の液晶の画像をVNCで受け取る。何が書かれているかは調べない。

const DEFAULT_VNC_PORT := 5901
const POLL_INTERVAL := 0.05
const RETRY_INTERVAL := 1.0
const LCD_SIZE := Vector2i(178, 128)

var lcd := PackedByteArray()
var lcd_texture: ImageTexture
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
			vnc.disconnect_from_host()
			vnc = StreamPeerTCP.new()
			step = Step.VERSION
			vnc.connect_to_host("127.0.0.1", vnc_port)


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
				lcd_texture.update(lcd_image())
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
