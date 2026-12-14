# Run on a disposable copy of the imported project, never the editor cache.
# Godot 4.7.2 decodes WebP into pixels and re-encodes them as lossless WebP.
# Reuse the original bitstream instead, keeping the native loader and UIDs.
extends SceneTree

const HEADER := 56  # GST2 v1, one non-mipmapped WebP image
const MIN_PSNR := 40.0
var saved := 0
var exact := 0

func _initialize() -> void:
	if not FileAccess.file_exists("res://.release-stage"):
		printerr("Expected an isolated release project")
		quit(1)
		return
	var sources := PackedStringArray(["res://assets/ui/key-art.png"])
	for dir: String in ["res://assets/maps/fullroom", "res://assets/backgrounds"]:
		for name in DirAccess.get_files_at(dir):
			if name.ends_with(".webp"):
				sources.append(dir.path_join(name))
	for path in sources:
		if not _repack(path):
			printerr("Unsafe texture replacement: ", path)
			quit(1)
			return
	print("RELEASE_TEXTURES exact_webp=%d bytes_saved=%d" % [exact, saved])
	quit(0 if exact > 0 else 1)

func _repack(source: String) -> bool:
	var config := ConfigFile.new()
	if config.load(source + ".import") != OK:
		return false
	var target := str(config.get_value("remap", "path", ""))
	if not target.begins_with("res://.godot/imported/") or not target.ends_with(".ctex"):
		return false
	var old := FileAccess.get_file_as_bytes(target)
	if old.size() <= HEADER or old.slice(0, 4).get_string_from_ascii() != "GST2" or old.decode_u32(4) != 1 \
			or old.decode_u32(36) != 2 or old.decode_u32(44) != 0 or old.decode_u32(52) != old.size() - HEADER \
			or old.slice(HEADER, HEADER + 4).get_string_from_ascii() != "RIFF":
		return false
	var before := CompressedTexture2D.new()
	if before.load(target) != OK:
		return false
	var original := before.get_image()
	var webp := source.ends_with(".webp")
	var raw := FileAccess.get_file_as_bytes(source) if webp else original.save_webp_to_buffer(true, 0.95)
	if raw.is_empty():
		return false
	if raw.size() + HEADER >= old.size():
		return true
	var candidate := Image.new()
	if candidate.load_webp_from_buffer(raw) != OK or original.get_size() != candidate.get_size():
		return false
	if webp:
		if original.get_data() != candidate.get_data():
			return false
		exact += 1
	else:
		# Title illustration only. Never apply lossy compression to sprites.
		if original.get_format() != Image.FORMAT_RGB8:
			return true
		var metrics := original.compute_image_metrics(candidate, false)
		if metrics.peak_snr < MIN_PSNR or metrics.max > 60.0:
			return true
		print("RELEASE_TITLE psnr_db=%.2f" % metrics.peak_snr)
	var header := old.slice(0, HEADER)
	header.encode_u32(52, raw.size())
	var file := FileAccess.open(target, FileAccess.WRITE)
	if file == null or not file.store_buffer(header) or not file.store_buffer(raw):
		return false
	file.close()
	var after := CompressedTexture2D.new()
	if after.load(target) != OK or before.get_size() != after.get_size() \
			or after.get_image().get_data() != candidate.get_data():
		return false
	saved += old.size() - raw.size() - HEADER
	return true
