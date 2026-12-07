"""Download the CC0 Poly Haven surface textures the scenes use into assets/surfaces/.

Each surface gets albedo.jpg and normal.jpg (OpenGL convention, as Godot expects) at 1k, the
asset budget for a play-set surface (docs/PERFORMANCE.md, section 7). No roughness map: under
these light rigs it adds little and costs a third of a surface's video memory, so materials use
a constant roughness. Their .import files are written VRAM-compressed with mipmaps, the normal
map marked as one and imported at NORMAL_LIMIT px. BACKDROP surfaces, only ever seen past the
play set, import their albedo at BACKDROP_LIMIT px and get no normal map.
Re-running skips files that are already present and verified, and removes maps a surface no
longer uses. Sources and authors go to assets/surfaces/SOURCES.json.
  python tools/scene_builders/download_surfaces.py
Scenes load them with common/surfaces.gd.
"""
import hashlib
import json
from pathlib import Path
import urllib.request

ROOT = Path(__file__).resolve().parents[2]
DESTINATION = ROOT / 'assets/surfaces'
RESOLUTION = '1k'
NORMAL_LIMIT = 512
BACKDROP_LIMIT = 512
# Runtime name -> Poly Haven texture id.
SURFACES = {
    # Sewer: an outfall in a wooded park.
    'mossy_stone_wall': 'mossy_stone_wall',
    'dressed_stone': 'stone_brick_wall_001',
    'mossy_cobbles': 'mossy_cobblestone',
    'bark': 'bark_brown_02',
    # Town gate: a red sandstone gatehouse and a plastered shop front.
    'red_sandstone': 'red_sandstone_wall',
    'blue_plaster': 'blue_plaster_weathered',
    'cream_plaster': 'beige_wall_001',
    'ochre_plaster': 'yellow_plaster',
    # Inn: plaster, the hearth's brick and the flagged floor.
    'old_plaster': 'worn_plaster_wall',
    'hearth_brick': 'castle_brick_07',
    'flagstones': 'monastery_stone_floor',
}
BACKDROP = {'bark', 'blue_plaster', 'cream_plaster', 'ochre_plaster'}
MAPS = {'albedo': 'Diffuse', 'normal': 'nor_gl'}


def fetch(url):
    request = urllib.request.Request(url, headers={'User-Agent': 'godot-chess-tools'})
    with urllib.request.urlopen(request, timeout=60) as response:
        return response.read()


def write_import(path, normal, limit):
    """VRAM-compressed with mipmaps (normal maps marked as such), keeping any existing uid."""
    settings = path.with_name(path.name + '.import')
    wanted = {'compress/mode': '2', 'compress/normal_map': '1' if normal else '0',
              'mipmaps/generate': 'true', 'process/size_limit': str(limit)}
    if not settings.is_file():
        lines = ['[remap]', '', 'importer="texture"', 'type="CompressedTexture2D"', '', '[params]', '']
    else:
        lines = settings.read_text(encoding='utf-8').splitlines()
    lines = [line for line in lines if line.split('=')[0] not in wanted]
    at = lines.index('[params]') + 1
    lines[at:at] = [f'{key}={value}' for key, value in wanted.items()]
    settings.write_text('\n'.join(lines) + '\n', encoding='utf-8')


def main():
    records = []
    for name, asset in SURFACES.items():
        folder = DESTINATION / name
        folder.mkdir(parents=True, exist_ok=True)
        manifest = json.loads(fetch('https://api.polyhaven.com/files/' + asset))
        info = json.loads(fetch('https://api.polyhaven.com/info/' + asset))
        backdrop = name in BACKDROP
        maps = {'albedo': MAPS['albedo']} if backdrop else MAPS
        for stale in folder.glob('*.jpg*'):
            if stale.name.split('.')[0] not in maps:
                stale.unlink()
        for runtime, key in maps.items():
            entry = manifest[key][RESOLUTION]['jpg']
            path = folder / f'{runtime}.jpg'
            if not path.is_file() or hashlib.md5(path.read_bytes()).hexdigest() != entry['md5']:
                path.write_bytes(fetch(entry['url']))
            if hashlib.md5(path.read_bytes()).hexdigest() != entry['md5']:
                raise RuntimeError(f'Checksum mismatch: {path}')
            normal = runtime == 'normal'
            write_import(path, normal, NORMAL_LIMIT if normal else BACKDROP_LIMIT if backdrop else 0)
        records.append({'name': name, 'id': asset, 'url': 'https://polyhaven.com/a/' + asset,
                        'license': 'CC0-1.0', 'authors': info.get('authors'),
                        'dimensions_mm': info.get('dimensions'), 'backdrop': backdrop})
        print('Downloaded and verified', name, '<-', asset, flush=True)
    (DESTINATION / 'SOURCES.json').write_text(json.dumps(records, indent=2) + '\n', encoding='utf-8')


if __name__ == '__main__':
    main()
