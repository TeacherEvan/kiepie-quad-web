"""Acceptance tests for the staged Kiepie Quad SFX pack.

These tests exercise the real stdlib generator; no audio package, external
service, or live Godot project is required.
"""

import importlib.util
import tempfile
import unittest
import wave
from pathlib import Path

GENERATOR = Path(__file__).resolve().parents[1] / "generate_sfx.py"
SPEC = importlib.util.spec_from_file_location("generate_sfx", GENERATOR)
assert SPEC is not None and SPEC.loader is not None
SFX = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(SFX)

EXPECTED_FILES = {
    "cannon_fire.wav",
    "dink.wav",
    "engine_loop.wav",
    "explosion.wav",
    "impact.wav",
    "kill.wav",
    "pickup.wav",
    "pop.wav",
    "respawn.wav",
    "scrape.wav",
    "turbo.wav",
    "ui_click.wav",
}


class SoundPackTests(unittest.TestCase):
    def test_registry_preserves_all_existing_runtime_filenames_once(self):
        names = [entry[0] for entry in SFX.SOUNDS]
        self.assertEqual(len(names), 12)
        self.assertEqual(len(set(names)), len(names))
        self.assertEqual(set(names), EXPECTED_FILES)

    def test_generator_can_write_complete_pack_to_a_staging_directory(self):
        with tempfile.TemporaryDirectory() as temp_dir:
            out = Path(temp_dir) / "candidate"
            manifest = SFX.generate_pack(out, seed=20261225)
            self.assertEqual(set(p.name for p in out.glob("*.wav")), EXPECTED_FILES)
            self.assertEqual(set(manifest), EXPECTED_FILES)
            self.assertTrue(all((out / name).stat().st_size > 44 for name in EXPECTED_FILES))

    def test_same_seed_produces_byte_identical_candidate_packs(self):
        with tempfile.TemporaryDirectory() as temp_dir:
            root = Path(temp_dir)
            a = root / "a"
            b = root / "b"
            SFX.generate_pack(a, seed=41029)
            SFX.generate_pack(b, seed=41029)
            for name in EXPECTED_FILES:
                self.assertEqual((a / name).read_bytes(), (b / name).read_bytes(), name)

    def test_each_candidate_is_finite_mono_pcm_with_click_safe_edges(self):
        with tempfile.TemporaryDirectory() as temp_dir:
            out = Path(temp_dir) / "candidate"
            SFX.generate_pack(out, seed=20261225)
            for name in EXPECTED_FILES:
                with self.subTest(name=name), wave.open(str(out / name), "rb") as wav:
                    self.assertEqual(wav.getframerate(), 22050)
                    self.assertEqual(wav.getnchannels(), 1)
                    self.assertEqual(wav.getsampwidth(), 2)
                    pcm = wav.readframes(wav.getnframes())
                    self.assertGreater(len(pcm), 0)
                    self.assertTrue(any(pcm), f"{name} is silent")
                    first = int.from_bytes(pcm[0:2], "little", signed=True)
                    last = int.from_bytes(pcm[-2:], "little", signed=True)
                    self.assertLessEqual(abs(first), 8, f"{name} has a hard attack edge")
                    self.assertLessEqual(abs(last), 8, f"{name} has a hard release edge")

    def test_engine_loop_wrap_boundary_is_exactly_seamless(self):
        with tempfile.TemporaryDirectory() as temp_dir:
            out = Path(temp_dir) / "candidate"
            SFX.generate_pack(out, seed=20261225)
            with wave.open(str(out / "engine_loop.wav"), "rb") as wav:
                self.assertEqual(wav.getnframes(), 44100)
                pcm = wav.readframes(wav.getnframes())
            self.assertEqual(pcm[:2], pcm[-2:])

    def test_manifest_reports_actual_file_sizes_and_durations(self):
        with tempfile.TemporaryDirectory() as temp_dir:
            out = Path(temp_dir) / "candidate"
            manifest = SFX.generate_pack(out, seed=20261225)
            for name, info in manifest.items():
                with wave.open(str(out / name), "rb") as wav:
                    self.assertEqual(info["frames"], wav.getnframes())
                    self.assertAlmostEqual(info["duration_s"], wav.getnframes() / 22050, places=6)
                    self.assertEqual(info["bytes"], (out / name).stat().st_size)
                    self.assertLessEqual(info["peak"], 0.97)


if __name__ == "__main__":
    unittest.main()
