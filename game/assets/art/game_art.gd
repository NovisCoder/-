extends RefCounted
## Shared texture cache for the first in-game art pass.

const DIRECTORY := "res://assets/art/first/"
static var _textures := {}


static func art_texture(key: String) -> Texture2D:
	if not _textures.has(key):
		var path := DIRECTORY + key + ".png"
		_textures[key] = load(path) if ResourceLoader.exists(path) else null
	return _textures[key] as Texture2D
