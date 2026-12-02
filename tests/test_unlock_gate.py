#!/usr/bin/env python3
"""Public context never unlocks hands-free (ProximityModel.js, run with node)."""

import json
import os
import shutil
import subprocess
import unittest

ROOT_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def allowed(value):
    with open(os.path.join(ROOT_DIR, "ProximityModel.js"), encoding="utf-8") as f:
        src = f.read().replace(".pragma library", "")
    prog = "(function(){" + src + ";console.log(JSON.stringify(isHandsFreeUnlockAllowed(" + json.dumps(value) + ")))})()"
    return json.loads(subprocess.run(["node", "-e", prog], capture_output=True, text=True, timeout=30, check=True).stdout)


@unittest.skipUnless(shutil.which("node"), "node is not installed")
class TestUnlockGate(unittest.TestCase):
    def test_public_blocks_hands_free_unlock(self):
        self.assertFalse(allowed("public"))
        self.assertFalse(allowed("PUBLIC"))

    def test_other_contexts_allow_it(self):
        for ctx in ("auto", "home", "office", "", None):
            self.assertTrue(allowed(ctx), ctx)

    def test_service_uses_the_gate_in_the_auto_unlock_decision(self):
        with open(os.path.join(ROOT_DIR, "Service.qml"), encoding="utf-8") as f:
            src = f.read()
        i = src.index("btSettings.autoUnlock === true")
        self.assertIn("isHandsFreeUnlockAllowed(btSettings.context)", src[i:i + 200])


if __name__ == "__main__":
    unittest.main()
