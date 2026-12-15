shader_type canvas_item;

// Atlas 3 has a pale line baked into the last three texels of blue floor tiles.
// Sample inside the tile, away from walls and furniture at either side.
void fragment() {
	ivec2 pixel = ivec2(UV / TEXTURE_PIXEL_SIZE);
	ivec2 tile = pixel / 64 * 64;
	if (pixel.y - tile.y >= 61) {
		vec3 stone = (texelFetch(TEXTURE, tile + ivec2(12, 60), 0).rgb
			+ texelFetch(TEXTURE, tile + ivec2(32, 60), 0).rgb
			+ texelFetch(TEXTURE, tile + ivec2(52, 60), 0).rgb) / 3.0;
		if (stone.b - stone.r > 0.1 && texelFetch(TEXTURE, tile + ivec2(32, 63), 0).r > 0.37) {
			COLOR = texelFetch(TEXTURE, ivec2(pixel.x, tile.y + 60), 0);
		}
	}
}
