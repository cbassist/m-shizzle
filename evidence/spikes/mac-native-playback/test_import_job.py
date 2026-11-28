"""Failure and completion boundaries for the local import runner."""
import io
import json
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import import_job


class ImportJobTests(unittest.TestCase):
    def test_copy_size_limit_never_creates_a_completed_job(self):
        with tempfile.TemporaryDirectory() as root:
            with patch.object(import_job, "MAX_BYTES", 4):
                with self.assertRaisesRegex(ValueError, "2 GiB"):
                    import_job.copy_bounded(io.BytesIO(b"12345"), Path(root) / "source.mp4")
            self.assertFalse((Path(root) / "delivery/manifest.json").exists())

    def test_existing_source_is_not_overwritten(self):
        with tempfile.TemporaryDirectory() as root:
            target = Path(root) / "source.mp4"
            target.write_bytes(b"retained")
            with self.assertRaises(FileExistsError):
                import_job.copy_bounded(io.BytesIO(b"replacement"), target)
            self.assertEqual(target.read_bytes(), b"retained")

    def test_failed_validation_does_not_run_separation_or_report_ready(self):
        with tempfile.TemporaryDirectory() as root:
            directory = Path(root) / "job"
            directory.mkdir()
            source = Path(root) / "original.mp4"
            source.write_bytes(b"not a video")
            (directory / "job.json").write_text(json.dumps({"file": str(source), "stage": "queued", "title": "Test", "artist": "Test"}))
            with patch.object(import_job.subprocess, "run", side_effect=RuntimeError("untrusted exception")) as run:
                import_job.run(directory)
            result = json.loads((directory / "job.json").read_text())
            self.assertEqual(result["stage"], "failed")
            self.assertNotIn("untrusted", result["message"])
            self.assertEqual(run.call_count, 1)
            self.assertNotIn("manifest", result)
            self.assertEqual(source.read_bytes(), b"not a video")

    def test_state_updates_preserve_source_and_atomically_replace_receipt(self):
        with tempfile.TemporaryDirectory() as root:
            directory = Path(root)
            (directory / "job.json").write_text(json.dumps({"stage": "queued", "title": "Song"}))
            import_job.write_state(directory, stage="verifying")
            state = json.loads((directory / "job.json").read_text())
            self.assertEqual(state["title"], "Song")
            self.assertEqual(state["stage"], "verifying")
            self.assertGreater(state["updated_at"], 0)
            self.assertFalse((directory / "job.tmp").exists())


if __name__ == "__main__":
    unittest.main()
