extends Node

# Godotが鳴らした音を、EV3RT_TEST_WAVで指定したWAVファイルに保存する。

var path := OS.get_environment("EV3RT_TEST_WAV")
var record := AudioEffectRecord.new()


func _ready() -> void:
	if path.is_empty():
		return
	AudioServer.add_bus_effect(0, record)
	record.set_recording_active(true)


func _exit_tree() -> void:
	if path.is_empty():
		return
	var wav := record.get_recording()
	if wav != null:
		wav.save_to_wav(path)
