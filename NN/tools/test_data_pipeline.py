"""Small invariant checks for taxonomy and partially downloaded photo ingestion."""
import io
from pathlib import Path
import tempfile
import unittest
import zipfile

from PIL import Image
from object_taxonomy import canonical, check_breeds
from prepare_corpus import iter_local_zip, photo60


class DataPipelineTest(unittest.TestCase):
    def test_breeds_and_distinct_animals(self):
        check_breeds()
        for name in ("pudel", "poodle", "spaniel", "bulldog", "puppy", "pug dog", "shepherd dog"):
            self.assertEqual(canonical(name), "dog")
        self.assertEqual(canonical("cardigan", dataset="stanford-dogs"), "dog")
        self.assertEqual(canonical("cardigan"), "cardigan")
        self.assertEqual(canonical("hot dog"), "hot dog")
        for name in ("fox", "wolf", "sheep", "cow", "cat"):
            self.assertEqual(canonical(name), name)
        self.assertEqual(canonical("mouse_(computer_equipment)"), "computer mouse")
        self.assertEqual(canonical("mouse"), "mouse")
        self.assertEqual(canonical("tank_(storage_vessel)"), "storage tank")
        self.assertEqual(canonical("tank"), "tank")
        self.assertNotEqual(canonical("plastic bag"), canonical("paper bag"))
        self.assertNotEqual(canonical("elk"), canonical("moose"))

    def test_direct_crop_preserves_rgb(self):
        source = Image.new("RGB", (120, 100), (17, 83, 191))
        rendered = photo60(source, [10, 10, 60, 60], [])
        self.assertEqual(rendered.size, (60, 60))
        self.assertEqual(rendered.mode, "RGB")
        self.assertEqual(rendered.getpixel((30, 30)), (17, 83, 191))
        self.assertIsNone(photo60(source, [0, 0, 7, 10], []))

    def test_mask_and_square_padding(self):
        source = Image.new("RGB", (100, 80), (13, 71, 119))
        rendered = photo60(source, [20, 20, 40, 20], [[20,20,60,20,60,40,20,40]])
        self.assertEqual(rendered.getpixel((30, 30)), (13, 71, 119))
        self.assertEqual(rendered.getpixel((30, 0)), (255, 255, 255))

    def test_only_complete_crc_checked_zip_members(self):
        archive = io.BytesIO()
        with zipfile.ZipFile(archive, "w", compression=zipfile.ZIP_STORED) as stream:
            stream.writestr("train2017/1.jpg", b"first image bytes")
            stream.writestr("train2017/2.jpg", b"second image bytes")
        contents = archive.getvalue()
        with zipfile.ZipFile(io.BytesIO(contents)) as stream:
            second = stream.infolist()[1].header_offset
        with tempfile.TemporaryDirectory(dir="build") as directory:
            path = Path(directory) / "archive.crdownload"
            path.write_bytes(contents[:second + 12])
            members = list(iter_local_zip(path, 0))
            self.assertEqual([(name, data) for name, data, _ in members],
                             [("train2017/1.jpg", b"first image bytes")])
            self.assertEqual(list(iter_local_zip(path, members[-1][2])), [])
            corrupted = bytearray(contents[:second])
            corrupted[-1] ^= 1
            path.write_bytes(corrupted)
            with self.assertRaises(ValueError):
                list(iter_local_zip(path, 0))


if __name__ == "__main__":
    unittest.main()
