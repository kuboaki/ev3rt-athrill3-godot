extends Node

# Godotが鳴らした音を、EV3RT_TEST_WAVで指定したWAVファイルに保存する。

var record := AudioEffectRecord.new()


func _ready() -> void:
	AudioServer.add_bus_effect(0, record)
	record.set_recording_active(true)


func _exit_tree() -> void:
	var wav := record.get_recording()
	var path := OS.get_environment("EV3RT_TEST_WAV")
	if wav != null and not path.is_empty():
		wav.save_to_wav(path)
