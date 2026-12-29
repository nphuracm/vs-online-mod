"""Small plaintext VSR6 fixtures for the offline replay report."""

from contextlib import redirect_stdout
import hashlib
import io
from pathlib import Path
import struct
import tempfile
import unittest

import replay_fps as fps


def encode(value):
    if isinstance(value, dict):
        return b"\3" + struct.pack("<I", len(value)) + b"".join(
            key.encode() + b"\0" + encode(item) for key, item in value.items())
    return b"\0" + struct.pack("<d", value)


def recording():
    meta = {"core": 4, "result": {"acc_score": 1008000, "ex_score": 99, "max_ex_score": 100},
            "environment": {"op_mirror": 0}, "final_environment": {"op_mirror": 1}}
    body = struct.pack("<4s4I", b"VSR6", 2, 5, 1, 1) + encode(meta)
    body += struct.pack("<5dHIBH", 0, 0, 0, 1, 0, 0, 0, 0, 1)
    body += b"\x02\xe8\x07" + struct.pack("<ddd", 1, -1, 2)
    for identity, error, outcome in [(0, -5, 9), (60, 10, 2), (1, 150, 4),
                                     (72, 30, 0), (136, 40, 0)]:
        body += struct.pack("<IBIIdBId", 1, identity, 0, 0, error, outcome, 0, -1)
    body += struct.pack("<IBB", 1, 10, 3) + struct.pack("<IdBdd", 1, 1000, 0, 1, 2)
    return body + hashlib.sha256(body).digest()


class ReplayReportTest(unittest.TestCase):
    def test_report(self):
        with tempfile.TemporaryDirectory(dir=Path(__file__).parent) as directory:
            path = Path(directory) / "sample.vsr"
            path.write_bytes(recording())
            meta, frames, obs = fps.read_frames(path)
            output = io.StringIO()
            with redirect_stdout(output):
                fps.report(meta, frames, obs, 3, None)
            self.assertEqual(obs.offsets, [-5, 10])
            self.assertEqual(obs.early[1], 1)
            self.assertEqual(obs.parts, {0: 3, 1: 1, 2: 1})
            for text in ("1,008,000  (V)", "99.00% PLAT", "Mean +2.50", "0 -> 1",
                         "Gauge roll 3", "offset 2–2 ms", "average 1000.00"):
                self.assertIn(text, output.getvalue())
            data = bytearray(recording())
            data[-1] ^= 1
            path.write_bytes(data)
            with self.assertRaisesRegex(ValueError, "checksum"):
                fps.read_frames(path)

    def test_no_results_or_hits(self):
        with redirect_stdout(io.StringIO()) as output:
            fps.report({}, [(0, 0, 0)], fps.Observations(), 3, None)
        self.assertIn("Score unavailable", output.getvalue())
        self.assertIn("0 successful", output.getvalue())
        self.assertIn("FPS unavailable", output.getvalue())

    def test_png_fields(self):
        details = fps.Report()
        digest = "abcd" * 16
        resource = "file/" + "曲" * 90
        meta = {"resources": {"files": {resource: digest}},
                "environment": {"op_mirror": 0}, "final_environment": {"op_mirror": 1}}
        with redirect_stdout(io.StringIO()):
            fps.print_details(meta, fps.Observations(), details)
        rows = fps.detail_rows(details)
        text = "".join(cell for _, cells in rows for cell in cells)
        self.assertIn(resource + ": " + '"' + digest + '"', text)
        self.assertIn('"op_mirror": 0 -> 1', text)
