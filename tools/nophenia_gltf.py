"""Local-only experiment: combine recovered Nophenia model, texture and clips.

Inputs are extracted from the user's own installation and outputs stay local.
This does not create an Unreal asset or claim that retargeting is correct.
"""
import argparse
import json
import re
import struct
from pathlib import Path



def read_glb(path):
    data = path.read_bytes()
    magic, version, length = struct.unpack_from('<4sII', data)
    if magic != b'glTF' or version != 2 or length != len(data):
        raise ValueError('Invalid local glTF file')
    offset = 12
    chunks = {}
    while offset < len(data):
        size, kind = struct.unpack_from('<I4s', data, offset)
        offset += 8
        chunks[kind] = data[offset:offset + size]
        offset += size
    return json.loads(chunks[b'JSON']), bytearray(chunks[b'BIN\0'])


def convert(model, scene, texture, output):
    gltf, binary = read_glb(model)
    names = {}
    for i, node in enumerate(gltf['nodes']):
        name = node.get('name')
        if name in names:
            names[name] = None
        else:
            names[name] = i

    def view(data):
        while len(binary) % 4:
            binary.append(0)
        start = len(binary)
        binary.extend(data)
        index = len(gltf.setdefault('bufferViews', []))
        gltf['bufferViews'].append({'buffer': 0, 'byteOffset': start, 'byteLength': len(data)})
        return index

    def accessor(values, width, kind, include_bounds=False):
        packed = struct.pack('<' + 'f' * len(values), *values)
        entry = {'bufferView': view(packed), 'componentType': 5126,
                 'count': len(values) // width, 'type': kind}
        if include_bounds:
            entry['min'] = [min(values)]
            entry['max'] = [max(values)]
        index = len(gltf.setdefault('accessors', []))
        gltf['accessors'].append(entry)
        return index

    png_view = view(texture.read_bytes())
    image_index = len(gltf.setdefault('images', []))
    gltf['images'].append({'bufferView': png_view, 'mimeType': 'image/png', 'name': 'local_player_texture'})
    texture_index = len(gltf.setdefault('textures', []))
    gltf['textures'].append({'source': image_index})
    material = next(m for m in gltf['materials'] if m.get('name') == 'Tex_LOPO_Dorothy')
    material['pbrMetallicRoughness']['baseColorFactor'] = [1, 1, 1, 1]
    material['pbrMetallicRoughness']['baseColorTexture'] = {'index': texture_index}

    source = scene.read_text(encoding='utf-8')
    sections = re.split(r'(?=^\[sub_resource type="Animation" )', source, flags=re.M)
    converted = []
    for name in ('idle', 'walk', 'run'):
        section = next(s for s in sections if re.search(r'^resource_name = "' + name + r'"$', s, re.M))
        section = section.split('\n[sub_resource', 1)[0].split('\n[node ', 1)[0]
        animation = {'name': name, 'channels': [], 'samplers': []}
        for block in re.split(r'(?=^tracks/\d+/type = )', section, flags=re.M)[1:]:
            kind = re.search(r'^tracks/\d+/type = "([^"]+)"', block, re.M).group(1)
            if kind not in ('rotation_3d', 'position_3d', 'scale_3d'):
                continue
            path = re.search(r'^tracks/\d+/path = NodePath\("chara/Armature/Skeleton3D:([^"]+)"\)', block, re.M)
            keys = re.search(r'^tracks/\d+/keys = PackedFloat32Array\(([^)]*)\)', block, re.M)
            if not path or not keys or names.get(path.group(1)) is None:
                raise ValueError(f'{name}: unsupported or missing animation target')
            values = [float(x.strip()) for x in keys.group(1).split(',')]
            width = 4 if kind == 'rotation_3d' else 3
            stride = width + 2  # Godot stores time, transition, components.
            if len(values) % stride:
                raise ValueError(f'{name}: malformed animation keys')
            rows = [values[i:i + stride] for i in range(0, len(values), stride)]
            times = [row[0] for row in rows]
            if any(a >= b for a, b in zip(times, times[1:])):
                raise ValueError(f'{name}: key times must increase')
            samples = [v for row in rows for v in row[2:]]
            sampler = {'input': accessor(times, 1, 'SCALAR', True),
                       'output': accessor(samples, width, 'VEC4' if width == 4 else 'VEC3'),
                       'interpolation': 'LINEAR'}
            idx = len(animation['samplers'])
            animation['samplers'].append(sampler)
            animation['channels'].append({'sampler': idx, 'target': {'node': names[path.group(1)],
                'path': {'rotation_3d': 'rotation', 'position_3d': 'translation', 'scale_3d': 'scale'}[kind]}})
        if not animation['channels']:
            raise ValueError(f'{name}: no bone tracks')
        converted.append(animation)
    gltf['animations'] = converted
    gltf['buffers'][0]['byteLength'] = len(binary)
    while len(binary) % 4:
        binary.append(0)
    js = json.dumps(gltf, separators=(',', ':')).encode()
    js += b' ' * (-len(js) % 4)
    total = 12 + 8 + len(js) + 8 + len(binary)
    output.write_bytes(struct.pack('<4sII', b'glTF', 2, total)
        + struct.pack('<I4s', len(js), b'JSON') + js
        + struct.pack('<I4s', len(binary), b'BIN\0') + binary)
    print('Private local output:', output)
    for animation in converted:
        print(animation['name'], len(animation['channels']), 'bone tracks')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    for argument in ('model', 'scene', 'texture', 'output'):
        parser.add_argument(argument, type=Path)
    args = parser.parse_args()
    convert(args.model, args.scene, args.texture, args.output)
