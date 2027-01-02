"""Experimental local-only playback data for the user's recovered model."""
import argparse
import copy
import math
from pathlib import Path

import numpy as np

import nophenia_skin as skin

def meshes_for(doc, binary):
    meshes = []
    for node in skin.selected_nodes(doc):
        primitive = doc['meshes'][node['mesh']]['primitives'][0]
        attributes = primitive['attributes']
        model_skin = doc['skins'][node['skin']]
        positions = skin.access(doc, binary, attributes['POSITION'])
        meshes.append((np.column_stack([positions, np.ones(len(positions))]),
                       skin.access(doc, binary, attributes['JOINTS_0']),
                       skin.access(doc, binary, attributes['WEIGHTS_0']),
                       model_skin['joints'],
                       skin.access(doc, binary, model_skin['inverseBindMatrices']).reshape(-1, 4, 4).transpose(0, 2, 1)))
    if not meshes:
        raise ValueError('No expected character meshes found')
    return meshes


def lerp_value(times, values, t, rotation):
    if t <= times[0]: return values[0]
    if t >= times[-1]: return values[-1]
    index = int(np.searchsorted(times, t, side='right'))
    left, right = values[index - 1], values[index]
    alpha = float((t - times[index - 1]) / (times[index] - times[index - 1]))
    if not rotation: return left + (right - left) * alpha
    dot = float(np.dot(left, right))
    if dot < 0: right, dot = -right, -dot
    dot = max(-1.0, min(1.0, dot))
    if dot > 0.9995:
        value = left + alpha * (right - left)
        return value / np.linalg.norm(value)
    angle = math.acos(dot)
    return (math.sin((1-alpha)*angle)*left + math.sin(alpha*angle)*right) / math.sin(angle)


def bake(doc, binary, meshes, clip, output, frame_count):
    tracks = []
    for channel in clip['channels']:
        sampler = clip['samplers'][channel['sampler']]
        times = skin.access(doc, binary, sampler['input']).reshape(-1)
        values = skin.access(doc, binary, sampler['output'])
        tracks.append((channel['target']['node'], channel['target']['path'], times, values))
    duration = max(float(track[2][-1]) for track in tracks)
    with output.open('w', encoding='utf-8') as f:
        f.write('return {duration=' + repr(duration) + ', frames={\n')
        for frame in range(frame_count):
            time = duration * frame / frame_count
            scene = copy.deepcopy(doc)
            for node, path, times, values in tracks:
                scene['nodes'][node][path] = lerp_value(times, values, time, path == 'rotation').tolist()
            transforms = skin.globals_for(scene)
            f.write('{\n')
            for vertices, joints, weights, bone_nodes, inverse in meshes:
                matrices = np.stack([transforms[j] for j in bone_nodes]) @ inverse
                posed = np.zeros((len(vertices), 4))
                for k in range(4):
                    posed += np.einsum('nij,nj->ni', matrices[joints[:, k]], vertices) * weights[:, k, None]
                for x, y, z, _ in posed:
                    f.write(f'{{X={-z*100:.4f},Y={x*100:.4f},Z={y*100:.4f}}},\n')
            f.write('},\n')
        f.write('}}\n')
    print(clip['name'], 'duration', round(duration, 3), 'frames', frame_count, 'bytes', output.stat().st_size)


def bake_all(model, output):
    output.mkdir(parents=True, exist_ok=True)
    doc, binary = skin.read_glb(model)
    skin.write_mesh(doc, binary, output / 'mesh.lua')
    meshes = meshes_for(doc, binary)
    animations = {a['name']: a for a in doc['animations']}
    for name, frames in (('idle', 32), ('walk', 24), ('run', 24)):
        bake(doc, binary, meshes, animations[name], output / (name + '.lua'), frames)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('model', type=Path)
    parser.add_argument('output', type=Path)
    args = parser.parse_args()
    bake_all(args.model, args.output)
