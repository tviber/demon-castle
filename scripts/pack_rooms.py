"""Rebuild native room textures from a directory of 64px-grid WebP maps.

This is a one-time art conversion, not a build dependency. To reproduce:
  git archive v0.0.2 godot/assets/maps/fullroom | tar -x -C /tmp
  python scripts/pack_rooms.py /tmp/godot/assets/maps/fullroom
Use Python 3, numpy, Pillow with WebP, scipy. Outputs are editable directly:
the first layout integer is the row width, followed by zero-based atlas IDs.
"""
import argparse
import json
from math import ceil
from pathlib import Path

import numpy as np
from PIL import Image
from scipy.spatial import cKDTree

TILE = 64
COLUMNS = 32
PROJECT = Path(__file__).resolve().parents[1] / 'godot'
TARGET = PROJECT / 'assets/maps/fullroom'


def read_maps(source):
    tiles, layouts = [], {}
    for path in sorted(source.glob('*.webp')):
        if path.stem == 'atlas':
            continue
        with Image.open(path) as image:
            if image.mode != 'RGB' or image.width % TILE or image.height % TILE:
                raise ValueError(f'Not an opaque 64px tile grid: {path}')
            width, height = image.width // TILE, image.height // TILE
            layouts[path.stem] = len(tiles), width, height
            grid = np.asarray(image).reshape(height, TILE, width, TILE, 3)
            tiles.extend(grid.transpose(0, 2, 1, 3, 4).reshape(-1, TILE, TILE, 3))
    if not tiles:
        raise ValueError('No maps to process')
    return np.array(tiles), layouts


def deduplicate(tiles):
    # 4x4 block averages cheaply rule out distant candidates. Verify each
    # match against the actual representative, never a transitive neighbor.
    blocks = tiles.reshape(-1, 4, 16, 4, 16, 3).mean(axis=(2, 4)).reshape(len(tiles), -1)
    tree = cKDTree(blocks)
    ids = np.full(len(tiles), -1)
    sources = []
    for i, tile in enumerate(tiles):
        if ids[i] >= 0:
            continue
        near = np.array(tree.query_ball_point(blocks[i], 5 * np.sqrt(blocks.shape[1])))
        near = near[ids[near] < 0]
        for start in range(0, len(near), 128):
            indices = near[start:start + 128]
            err = (tiles[indices].astype('f') - tile) ** 2
            # The local bound protects small ornaments and tile-edge detail.
            local = err.reshape(-1, 8, 8, 8, 8, 3).mean((2, 4, 5))
            good = (err.mean((1, 2, 3)) <= 5**2) & (local.max((1, 2)) <= 14**2)
            ids[indices[good]] = len(sources)
        sources.append(i)
    return tiles[sources], ids


def has_blue_seam(tile, atlas_id):
    if atlas_id == 1:
        # Cobblestone has a pale last scanline and two rows of bleed.
        # Exclude mixed pillar/trim tiles and the violet threshold.
        stone = tile[:61].astype(np.int16)
        return (np.mean(stone[..., 2] - stone[..., 0] > 64) >= .98
                and np.median(tile[-1, :, 0] - stone[-1, :, 0]) > 96)
    stone = tile[60, [12, 32, 52]].mean(axis=0)
    return stone[2] - stone[0] > .10 * 255 and tile[63, 32, 0] > .37 * 255


def bake_blue_seams(tiles, ids, rooms, layouts, atlas_id):
    """Bake edge repairs once, splitting tiles shared with other palettes."""
    selected = np.zeros(len(ids), dtype=bool)
    for name, (offset, width, height) in layouts.items():
        if rooms[name].get('atlas_id') == atlas_id:
            selected[offset:offset + width * height] = True
    shared_elsewhere = set(ids[~selected])
    added = []
    for tile_id in np.unique(ids[selected]):
        tile = tiles[tile_id]
        if not has_blue_seam(tile, atlas_id):
            continue
        fixed = tile.copy()
        fixed[61:64] = tile[60]
        if tile_id in shared_elsewhere:
            ids[selected & (ids == tile_id)] = len(tiles) + len(added)
            added.append(fixed)
        else:
            tiles[tile_id] = fixed
    return np.concatenate((tiles, added), axis=0) if added else tiles



def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('source', type=Path)
    parser.add_argument('--out', type=Path, default=TARGET)
    args = parser.parse_args()
    tiles, layouts = read_maps(args.source)
    unique, ids = deduplicate(tiles)
    rooms = json.loads((PROJECT / 'data/rooms_walk.json').read_text())['rooms']
    for atlas_id in (3, 1):
        unique = bake_blue_seams(unique, ids, rooms, layouts, atlas_id)
    atlas = np.zeros((ceil(len(unique) / COLUMNS) * COLUMNS, TILE, TILE, 3), np.uint8)
    atlas[:len(unique)] = unique
    grid = atlas.reshape(-1, COLUMNS, TILE, TILE, 3).transpose(0, 2, 1, 3, 4)
    out = args.out
    out.mkdir(exist_ok=True, parents=True)
    Image.fromarray(grid.reshape(-1, COLUMNS * TILE, 3)).save(
        out / 'atlas.webp', quality=100, method=6, lossless=True)
    for name, (offset, width, height) in layouts.items():
        layout = ids[offset:offset + width * height].reshape(height, width)
        rows = ',\n'.join(','.join(map(str, row)) for row in layout)
        (out / (name + '.tres')).write_text(f'''[gd_resource type="ImageTexture" load_steps=2 format=3]

[ext_resource type="Script" path="res://scripts/core/room_texture.gd" id="1"]

[resource]
script = ExtResource("1")
layout = PackedInt32Array({width},
{rows})
''')
    print(f'{len(layouts)} maps: {len(tiles)} tiles -> {len(unique)} shared tiles')


if __name__ == '__main__':
    main()
