import importlib.util
from pathlib import Path
import struct
import unittest

spec = importlib.util.spec_from_file_location('direct', Path(__file__).resolve().parents[2] / 'scripts/package-direct.py')
direct = importlib.util.module_from_spec(spec)
spec.loader.exec_module(direct)


class DirectPackagingTests(unittest.TestCase):
    def fixture(self):
        header = struct.pack('<IiiIIIII', 0xfeedfacf, 0x100000c, 0, 2, 1, 8, 0, 0)
        return header + struct.pack('<II', 0x24, 8) + bytes(256) + b'unchanged section payload'

    def test_removes_old_shim_and_preserves_payload(self):
        image = direct.repair.inject(self.fixture(), '@executable_path/Frameworks/' + direct.LEGACY_SHIM)
        result = direct.without_legacy_shim(image)
        self.assertEqual(result, self.fixture())
        self.assertEqual(len(result), len(image))

    def test_retains_other_addons_and_main_tweak(self):
        image = direct.repair.inject(self.fixture(), '@rpath/YTMusicUltimate.dylib')
        image = direct.repair.inject(image, '@executable_path/Frameworks/' + direct.LEGACY_SHIM)
        image = direct.repair.inject(image, '@rpath/YTMABConfig.dylib')
        result = direct.without_legacy_shim(image)
        self.assertIn(b'@rpath/YTMusicUltimate.dylib\0', result)
        self.assertIn(b'@rpath/YTMABConfig.dylib\0', result)
        self.assertNotIn(direct.LEGACY_SHIM.encode(), result)
        self.assertEqual(struct.unpack_from('<I', result, 16)[0], 3)

    def test_does_not_change_images_without_legacy_shim(self):
        image = direct.repair.inject(self.fixture(), '@rpath/YTMusicUltimate.dylib')
        self.assertEqual(direct.without_legacy_shim(image), image)

    def test_rejects_invalid_load_command(self):
        image = bytearray(self.fixture())
        struct.pack_into('<I', image, 36, 0)
        with self.assertRaisesRegex(ValueError, 'command'):
            direct.without_legacy_shim(image)

    def test_rejects_non_macho(self):
        with self.assertRaisesRegex(ValueError, 'Mach-O'):
            direct.without_legacy_shim(b'not a binary')
