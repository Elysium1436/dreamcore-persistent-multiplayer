"""Prepare skinning data for the locally recovered Nophenia character."""

import numpy as np

from nophenia_gltf import read_glb

SELECTED_MESHES = frozenset({'head', 'old_body', 'collar', 'tail', 'tail_ribbon'})


def selected_nodes(doc):
    nodes = [node for node in doc['nodes']
             if node.get('name') in SELECTED_MESHES and 'mesh' in node and 'skin' in node]
    names = [node['name'] for node in nodes]
    if len(names) != len(SELECTED_MESHES) or set(names) != SELECTED_MESHES:
        raise ValueError('The local character has an unexpected mesh layout')
    return nodes


def matrix(node):
    if 'matrix' in node:
        return np.array(node['matrix'], dtype=np.float64).reshape(4, 4, order='F')
    x, y, z, w = node.get('rotation', [0, 0, 0, 1])
    rot = np.array([
        [1-2*(y*y+z*z), 2*(x*y-z*w), 2*(x*z+y*w), 0],
        [2*(x*y+z*w), 1-2*(x*x+z*z), 2*(y*z-x*w), 0],
        [2*(x*z-y*w), 2*(y*z+x*w), 1-2*(x*x+y*y), 0],
        [0, 0, 0, 1]], dtype=np.float64)
    rot[:3, :3] *= np.array(node.get('scale', [1, 1, 1]))
    rot[:3, 3] = node.get('translation', [0, 0, 0])
    return rot


def access(doc, binary, index):
    a = doc['accessors'][index]
    b = doc['bufferViews'][a['bufferView']]
    dtypes = {5121: '<u1', 5123: '<u2', 5125: '<u4', 5126: '<f4'}
    widths = {'SCALAR': 1, 'VEC2': 2, 'VEC3': 3, 'VEC4': 4, 'MAT4': 16}
    dtype = np.dtype(dtypes[a['componentType']]); width = widths[a['type']]
    start = b.get('byteOffset', 0) + a.get('byteOffset', 0)
    stride = b.get('byteStride', dtype.itemsize * width)
    return np.ndarray((a['count'], width), dtype=dtype, buffer=binary,
                      offset=start, strides=(stride, dtype.itemsize)).copy()


def globals_for(doc):
    out = [None] * len(doc['nodes'])
    def walk(i, parent):
        out[i] = parent @ matrix(doc['nodes'][i])
        for child in doc['nodes'][i].get('children', []):
            walk(child, out[i])
    for node in doc['scenes'][doc.get('scene', 0)]['nodes']:
        walk(node, np.eye(4))
    return out


def write_mesh(doc, binary, output):
    transforms = globals_for(doc)
    merged_vertices, merged_uv, merged_indices = [], [], []
    for node in selected_nodes(doc):
        primitive = doc['meshes'][node['mesh']]['primitives'][0]
        attr = primitive['attributes']; skin = doc['skins'][node['skin']]
        positions = access(doc, binary, attr['POSITION'])
        joints = access(doc, binary, attr['JOINTS_0'])
        weights = access(doc, binary, attr['WEIGHTS_0'])
        inverse = access(doc, binary, skin['inverseBindMatrices']).reshape(-1, 4, 4).transpose(0, 2, 1)
        matrices = np.stack([transforms[j] for j in skin['joints']]) @ inverse
        homogeneous = np.column_stack([positions, np.ones(len(positions))])
        posed = np.zeros((len(positions), 4))
        for k in range(4):
            posed += np.einsum('nij,nj->ni', matrices[joints[:, k]], homogeneous) * weights[:, k, None]
        uv = access(doc, binary, attr['TEXCOORD_0'])
        indices = access(doc, binary, primitive['indices']).reshape(-1, 3)
        base = len(merged_vertices)
        for x, y, z, _ in posed:
            merged_vertices.append((-z * 100, x * 100, y * 100))
        merged_uv.extend(uv.tolist())
        # Both orientations keep the imported geometry visible from either side.
        for a, b, c in indices:
            merged_indices.extend([int(a)+base, int(b)+base, int(c)+base,
                                   int(c)+base, int(b)+base, int(a)+base])
    if not merged_vertices:
        raise ValueError('No expected character meshes found')
    with output.open('w', encoding='utf-8') as f:
        f.write('return {vertices={\n')
        for x, y, z in merged_vertices:
            f.write(f'{{X={x:.5f},Y={y:.5f},Z={z:.5f}}},\n')
        f.write('}, uv={\n')
        for u, v in merged_uv:
            f.write(f'{{X={u:.6f},Y={v:.6f}}},\n')
        f.write('}, triangles={\n')
        f.write(','.join(str(i) for i in merged_indices))
        f.write('}}\n')
    print('Local character geometry:', len(merged_vertices), 'vertices,', len(merged_indices)//3, 'triangles')
