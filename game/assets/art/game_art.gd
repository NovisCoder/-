extends RefCounted
## Shared texture cache for the first in-game art pass.

const DIRECTORY := "res://assets/art/first/"
static var _textures := {}


static func art_texture(key: String, extension := ".png") -> Texture2D:
	var path := DIRECTORY + key + extension
	if not _textures.has(path):
		_textures[path] = load(path) if ResourceLoader.exists(path) else null
	return _textures[path] as Texture2D
