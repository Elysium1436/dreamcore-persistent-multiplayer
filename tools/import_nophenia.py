#!/usr/bin/env python3
"""Import the Nophenia character from a local installation, for local use only.

The game files and generated character data never enter this repository. The
result is an experimental runtime-rendered avatar; restart Dreamcore afterward.
"""
from __future__ import annotations

import argparse
import hashlib
import os
import shutil
import subprocess
import sys
import tempfile
import urllib.request
import zipfile
from pathlib import Path

GDRE_VERSION = '2.7.4'
GDRE_HASH = 'af24c563eee501effb194d83595de64696c32547b2246034dbfb891a24bfa0ad'
GDRE_URL = ('https://github.com/GDRETools/gdsdecomp/releases/download/v2.7.4/'
            'GDRE_tools-v2.7.4-windows.zip')
GDRE_FILES = {
    'gdre_tools.exe': 'dbcda88ded28b4c9cd0252ba5a4e9af416f91766d9067ca930876e7d4e07215a',
    'gdre_tools.pck': '150c5f4d585e88d113d71c3e479cc1cf8c56d563a03ac36dd011204558609150',
    'GodotMonoDecompNativeAOT.dll': '9e5325bdb219331048b3ae7a6fc7e4737e00157383095d73f141bf4ecfb2c54d',
}
DEFAULT_GAME = Path(r'C:\Program Files (x86)\Steam\steamapps\common\nophenia\nophenia.exe')


def ensure_numpy(cache: Path) -> None:
    try:
        import numpy  # noqa: F401
        return
    except ImportError:
        pass
    target = cache / 'python-deps'
    if target.is_dir():
        sys.path.insert(0, str(target))
        try:
            import numpy  # noqa: F401
            return
        except ImportError:
            pass
    print('Installing NumPy into the multiplayer tool cache...', flush=True)
    subprocess.run([sys.executable, '-m', 'pip', 'install', '--target', str(target),
                    'numpy>=1.26,<3'], check=True)
    if str(target) not in sys.path:
        sys.path.insert(0, str(target))
    import numpy  # noqa: F401


def ensure_gdre(cache: Path) -> Path:
    folder = cache / ('gdre-' + GDRE_VERSION)
    tool = folder / 'gdre_tools.exe'
    def matches(name: str, expected: str) -> bool:
        path = folder / name
        if not path.is_file():
            return False
        digest = hashlib.sha256()
        with path.open('rb') as source:
            for block in iter(lambda: source.read(1024 * 1024), b''):
                digest.update(block)
        return digest.hexdigest() == expected

    if all(matches(name, expected) for name, expected in GDRE_FILES.items()):
        return tool
    folder.mkdir(parents=True, exist_ok=True)
    archive = folder / 'release.zip'
    print('Downloading GDRE Tools from its official release...', flush=True)
    request = urllib.request.Request(GDRE_URL, headers={'User-Agent': 'Dreamcore-Multiplayer-Importer'})
    digest = hashlib.sha256()
    with urllib.request.urlopen(request, timeout=60) as response, archive.open('wb') as out:
        while block := response.read(1024 * 1024):
            digest.update(block)
            out.write(block)
    if digest.hexdigest() != GDRE_HASH:
        raise ValueError('GDRE Tools download failed its SHA-256 check')
    with zipfile.ZipFile(archive) as zf:
        # Only these fixed filenames are extracted; archive paths cannot escape.
        for name in GDRE_FILES:
            with zf.open(name) as source, (folder / name).open('wb') as destination:
                shutil.copyfileobj(source, destination)
    if not all(matches(name, expected) for name, expected in GDRE_FILES.items()):
        raise ValueError('Extracted GDRE Tools files failed their SHA-256 checks')
    return tool


def run_gdre(tool: Path, game: Path, output: Path, command: str, includes: list[str]) -> None:
    output.mkdir(parents=True, exist_ok=True)
    args = [str(tool), '--headless', f'--{command}={game}', f'--output={output}']
    args.extend('--include=' + pattern for pattern in includes)
    flags = subprocess.CREATE_NO_WINDOW if os.name == 'nt' else 0
    result = subprocess.run(args, cwd=tool.parent, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                            creationflags=flags, timeout=240, check=False)
    log = output / 'import-command.log'
    log.write_bytes(result.stdout)
    if result.returncode:
        raise RuntimeError(f'GDRE {command} failed. See {log}')


def import_avatar(game: Path, cache: Path, destination: Path, tool: Path) -> None:
    if not game.is_file():
        raise FileNotFoundError(f'Nophenia executable not found: {game}')
    if not tool.is_file():
        raise FileNotFoundError(f'GDRE Tools executable not found: {tool}')
    work = Path(tempfile.mkdtemp(prefix='nophenia-', dir=cache))
    scene_dir, recover_dir, built = work / 'scene', work / 'recovered', work / 'built'
    print('Reading the character scene from your local Nophenia installation...', flush=True)
    run_gdre(tool, game, scene_dir, 'extract', ['res://resource/nia.tscn'])
    print('Recovering the local character mesh and texture...', flush=True)
    run_gdre(tool, game, recover_dir, 'recover', [
        'res://stage/mesh/player.fbx.import',
        'res://.godot/imported/player.fbx-*.scn',
        'res://texture/player.png.import',
        'res://.godot/imported/player.png-*.ctex',
    ])
    scene = scene_dir / 'resource/nia.tscn'
    model = recover_dir / '.assets/stage/mesh/player.glb'
    texture = recover_dir / 'texture/player.png'
    for path in (scene, model, texture):
        if not path.is_file():
            raise FileNotFoundError(f'Expected character asset was not recovered: {path}')
    print('Preparing the local mesh and its idle, walk and run clips...', flush=True)
    from nophenia_gltf import convert
    from nophenia_bake import bake_all
    built.mkdir(parents=True, exist_ok=True)
    glb = work / 'local-character.glb'
    convert(model, scene, texture, glb)
    bake_all(glb, built)
    shutil.copyfile(texture, built / 'player.png')
    expected = ('mesh.lua', 'player.png', 'idle.lua', 'walk.lua', 'run.lua')
    for name in expected:
        path = built / name
        if not path.is_file() or not 0 < path.stat().st_size < 20_000_000:
            raise ValueError(f'Invalid generated avatar file: {name}')
    destination.mkdir(parents=True, exist_ok=True)
    for name in expected:
        temporary = destination / (name + '.new')
        shutil.copyfile(built / name, temporary)
        os.replace(temporary, destination / name)
    print(f'Installed the local avatar in {destination}', flush=True)
    print('Restart Dreamcore, then press F3 and select Nophenia character.', flush=True)
    print('Other players need their own local import to see this avatar.', flush=True)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--game', type=Path, default=DEFAULT_GAME,
                        help='path to your local nophenia.exe')
    parser.add_argument('--gdre', type=Path, help='use an existing GDRE Tools executable')
    args = parser.parse_args()
    if os.name != 'nt' or not os.environ.get('LOCALAPPDATA'):
        parser.error('This installer currently requires Windows and LOCALAPPDATA.')
    cache = Path(os.environ['LOCALAPPDATA']) / 'DreamcoreMP' / 'import-cache'
    destination = Path(os.environ['LOCALAPPDATA']) / 'DreamcoreMP' / 'avatars' / 'nophenia'
    cache.mkdir(parents=True, exist_ok=True)
    try:
        if not args.game.is_file():
            raise FileNotFoundError(f'Nophenia executable not found: {args.game}')
        ensure_numpy(cache)
        tool = args.gdre or ensure_gdre(cache)
        import_avatar(args.game, cache, destination, tool)
    except (OSError, ValueError, RuntimeError, subprocess.SubprocessError, ImportError, KeyError) as exc:
        print(f'Could not import the Nophenia avatar: {exc}', file=sys.stderr)
        return 1
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
