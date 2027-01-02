import json
import struct
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'tools'))
from import_nophenia import import_avatar
from nophenia_gltf import convert, read_glb


def write_glb(path: Path, document: dict) -> None:
    body = json.dumps(document).encode('utf-8')
    body += b' ' * (-len(body) % 4)
    binary = b'\0' * 4
    total = 12 + 8 + len(body) + 8 + len(binary)
    path.write_bytes(struct.pack('<4sII', b'glTF', 2, total)
                     + struct.pack('<I4s', len(body), b'JSON') + body
                     + struct.pack('<I4s', len(binary), b'BIN\0') + binary)


def clip(name: str, bone: str = 'hip') -> str:
    return (f'[sub_resource type="Animation" id="{name}"]\n'
            f'resource_name = "{name}"\n'
            'tracks/0/type = "rotation_3d"\n'
            f'tracks/0/path = NodePath("chara/Armature/Skeleton3D:{bone}")\n'
            'tracks/0/keys = PackedFloat32Array(0, 1, 0, 0, 0, 1, 1, 1, 0, 0, 1, 0)\n')


class LocalNopheniaImportTests(unittest.TestCase):
    def test_converts_texture_and_three_bone_animations(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            model, scene, texture, output = (root / n for n in ('model.glb', 'scene.tscn', 'texture.png', 'out.glb'))
            write_glb(model, {'asset': {'version': '2.0'}, 'buffers': [{'byteLength': 4}],
                              'nodes': [{'name': 'hip'}], 'materials': [{'name': 'Tex_LOPO_Dorothy',
                                  'pbrMetallicRoughness': {'baseColorFactor': [0, 0, 0, 1]}}]})
            scene.write_text('\n'.join(clip(n) for n in ('idle', 'walk', 'run')), encoding='utf-8')
            texture.write_bytes(b'local texture bytes')
            convert(model, scene, texture, output)
            converted, payload = read_glb(output)
            self.assertEqual([a['name'] for a in converted['animations']], ['idle', 'walk', 'run'])
            self.assertTrue(all(len(a['channels']) == 1 for a in converted['animations']))
            self.assertEqual(converted['animations'][0]['channels'][0]['target']['node'], 0)
            self.assertIn(b'local texture bytes', payload)
            self.assertEqual(converted['materials'][0]['pbrMetallicRoughness']['baseColorTexture']['index'], 0)

    def test_missing_source_does_not_create_destination(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            with self.assertRaises(FileNotFoundError):
                import_avatar(root / 'missing.exe', root, root / 'avatar', root / 'missing-tool.exe')
            self.assertFalse((root / 'avatar').exists())


if __name__ == '__main__':
    unittest.main()
