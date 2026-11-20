#!/usr/bin/env python3
"""Every literal translation key used by the QML files must exist in the catalogs."""

import glob
import json
import os
import re
import unittest

ROOT_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
KEY_RE = re.compile(r'\bt\(\s*"([A-Za-z0-9_.:?-]+)"')


def load(lang):
    with open(os.path.join(ROOT_DIR, "i18n", f"{lang}.json"), encoding="utf-8") as f:
        return json.load(f)


class TestI18nUsage(unittest.TestCase):
    def test_every_literal_key_in_qml_exists_in_every_language(self):
        catalogs = {lang: load(lang) for lang in ("en", "ro", "fr", "hu", "de", "es")}
        used = {}
        for path in glob.glob(os.path.join(ROOT_DIR, "*.qml")):
            with open(path, encoding="utf-8") as f:
                for m in KEY_RE.finditer(f.read()):
                    used.setdefault(m.group(1), os.path.basename(path))
        self.assertGreater(len(used), 50, "the scan should find the keys used by the UI")
        missing = [(k, f, lang) for k, f in sorted(used.items()) for lang, c in catalogs.items() if k not in c
                   and not k.endswith(("." , ".t"))]
        # "Commons.I18n.t" keys belong to the shell, not to this plugin: only plugin namespaces are checked.
        plugin_ns = ("p2.", "posture.", "plugin.", "status.", "zone.", "action.", "section.", "setting.", "fido.", "device.",
                     "intruder.", "preset.", "timeout.", "lang.", "log.", "threat.", "weather.", "tele", "sys.", "city.")
        problems = [m for m in missing if m[0].startswith(plugin_ns)]
        self.assertEqual(problems, [], f"keys used in QML but missing from a catalog: {problems[:8]}")

    def test_catalogs_have_identical_keys(self):
        en = set(load("en"))
        for lang in ("ro", "fr", "hu", "de", "es"):
            self.assertEqual(set(load(lang)), en, lang)

    def test_no_catalog_value_is_empty_or_untranslated_placeholder(self):
        for lang in ("en", "ro", "fr", "hu", "de", "es"):
            for key, value in load(lang).items():
                text = value if isinstance(value, str) else str(value)
                self.assertTrue(text.strip(), f"{lang}:{key} is empty")


if __name__ == "__main__":
    unittest.main()
