import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parents[2] / "scripts" / "select-ui-simulator.py"


class SelectUISimulatorTests(unittest.TestCase):
    def test_selects_available_device_on_newest_ios_runtime_and_requires_family(self):
        data = {"devices": {
            "com.apple.CoreSimulator.SimRuntime.iOS-25-4": [
                {"name": "iPhone Old", "udid": "old-phone", "isAvailable": True}],
            "com.apple.CoreSimulator.SimRuntime.iOS-26-5": [
                {"name": "iPhone New", "udid": "new-phone", "isAvailable": True},
                {"name": "iPad Missing", "udid": "missing", "isAvailable": False}],
            "com.apple.CoreSimulator.SimRuntime.watchOS-27-0": [
                {"name": "iPhone Wrong Runtime", "udid": "wrong", "isAvailable": True}],
        }}
        with tempfile.TemporaryDirectory() as directory:
            source = Path(directory) / "devices.json"
            source.write_text(json.dumps(data), encoding="utf-8")
            phone = subprocess.run([sys.executable, str(SCRIPT), str(source), "iPhone"], capture_output=True, text=True, check=True)
            self.assertEqual(phone.stdout.strip(), "new-phone")
            pad = subprocess.run([sys.executable, str(SCRIPT), str(source), "iPad"], capture_output=True, text=True)
            self.assertNotEqual(pad.returncode, 0)
            self.assertIn("No available iPad", pad.stderr)


if __name__ == "__main__":
    unittest.main()
