#!/usr/bin/env python3
"""Automated test suite for Proximity Lock (samara-hub-ro.proximity-lock)."""

import importlib.machinery
import importlib.util
import contextlib
import io
import json
import os
import stat
import subprocess
import tempfile
import unittest

ROOT_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BT_BIN = os.path.join(ROOT_DIR, "bin", "proximity-lock-bt")


def load_proximity_lock_bt():
    loader = importlib.machinery.SourceFileLoader("proximity_lock_bt", BT_BIN)
    spec = importlib.util.spec_from_loader("proximity_lock_bt", loader)
    mod = importlib.util.module_from_spec(spec)
    loader.exec_module(mod)
    return mod


class TestProximityLockBt(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.bt = load_proximity_lock_bt()

    def test_normalize_mac(self):
        self.assertEqual(self.bt.normalize_mac("aa:bb:cc:dd:ee:ff"), "AA:BB:CC:DD:EE:FF")
        self.assertEqual(self.bt.normalize_mac("aa-bb-cc-dd-ee-ff"), "AA:BB:CC:DD:EE:FF")
        self.assertEqual(self.bt.normalize_mac("invalid-mac"), "")
        self.assertEqual(self.bt.normalize_mac("AA:BB:CC:DD:EE"), "")

    def test_fingerprint_determinism_and_spoof_sensitivity(self):
        uuids_a = [
            "0000110e-0000-1000-8000-00805f9b34fb",
            "0000110a-0000-1000-8000-00805f9b34fb",
            "ephemeral-custom-uuid-ignored",
        ]
        uuids_b = [
            "0000110a-0000-1000-8000-00805f9b34fb",
            "0000110e-0000-1000-8000-00805f9b34fb",
        ]
        fp1 = self.bt.compute_device_fingerprint(
            "aa:bb:cc:dd:ee:ff", "public", "bluetooth:v0094p0004d0100", 2360344, uuids_a
        )
        fp2 = self.bt.compute_device_fingerprint(
            "AA:BB:CC:DD:EE:FF", "public", "bluetooth:v0094p0004d0100", 2360344, uuids_b
        )
        self.assertEqual(fp1, fp2)
        self.assertEqual(len(fp1), 24)

        fp_spoof = self.bt.compute_device_fingerprint(
            "AA:BB:CC:DD:EE:FF", "random", "bluetooth:v0000p0000d0000", 0, uuids_b
        )
        self.assertNotEqual(fp1, fp_spoof)

    def test_rssi_normalization_golden_and_dbm(self):
        m_near = self.bt.normalize_rssi_metrics(-2, None, "BR/EDR")
        self.assertEqual(m_near["rssiScale"], "golden_db")
        self.assertEqual(m_near["proximityZone"], "near")
        self.assertGreaterEqual(m_near["signalPercent"], 85)

        m_far = self.bt.normalize_rssi_metrics(-14, None, "BR/EDR")
        self.assertEqual(m_far["proximityZone"], "far")

        m_ble_near = self.bt.normalize_rssi_metrics(-55, None, "LE")
        self.assertEqual(m_ble_near["rssiScale"], "absolute_dbm")
        self.assertEqual(m_ble_near["proximityZone"], "near")

        m_ble_vfar = self.bt.normalize_rssi_metrics(-88, None, "LE")
        self.assertEqual(m_ble_vfar["proximityZone"], "very_far")

        m_unreach = self.bt.normalize_rssi_metrics(0, None, "BR/EDR", l2cap_reachable=False)
        self.assertEqual(m_unreach["rssiScale"], "unreachable")
        self.assertEqual(m_unreach["proximityZone"], "very_far")
        self.assertLessEqual(m_unreach["signalPercent"], 15)

    def test_settings_persistence_and_0600_permissions(self):
        with tempfile.TemporaryDirectory() as tmp:
            dev_file = os.path.join(tmp, "proximity-lock-device.json")
            set_file = os.path.join(tmp, "proximity-lock-settings.json")
            int_file = os.path.join(tmp, "proximity-lock-intruders.json")
            env = dict(os.environ)
            env["PROXIMITY_LOCK_DEVICE_FILE"] = dev_file
            env["PROXIMITY_LOCK_SETTINGS_FILE"] = set_file
            env["PROXIMITY_LOCK_INTRUDERS_FILE"] = int_file
            for k, f in (("PROXIMITY_LOCK_JOURNAL_FILE", "journal.jsonl"), ("PROXIMITY_LOCK_BASELINE_FILE", "baseline.json"), ("PROXIMITY_LOCK_EVIDENCE_DIR", "evidence")):
                env[k] = os.path.join(os.path.dirname(int_file), f)

            res = subprocess.run(
                [BT_BIN, "set", "graceSeconds", "15"],
                env=env,
                capture_output=True,
                text=True,
                check=True,
            )
            payload = json.loads(res.stdout)
            self.assertEqual(payload["settings"]["graceSeconds"], 15)
            self.assertEqual(payload["settings"]["lockScreenTimeoutSec"], 3600)
            self.assertTrue(payload["settings"]["cyberHud"])

            mode = stat.S_IMODE(os.stat(set_file).st_mode)
            self.assertEqual(mode, 0o600)

            # Test master enabled toggle command
            self.assertTrue(payload["settings"]["enabled"])
            res_off = subprocess.run(
                [BT_BIN, "toggle"],
                env=env,
                capture_output=True,
                text=True,
                check=True,
            )
            payload_off = json.loads(res_off.stdout)
            self.assertFalse(payload_off["settings"]["enabled"])

            res_on = subprocess.run(
                [BT_BIN, "toggle"],
                env=env,
                capture_output=True,
                text=True,
                check=True,
            )
            payload_on = json.loads(res_on.stdout)
            self.assertTrue(payload_on["settings"]["enabled"])

            # Test intruder logging and clearing (time, attempt number and phone state only)
            res_int = subprocess.run(
                [BT_BIN, "log-intruder", "2", "away"],
                env=env,
                capture_output=True,
                text=True,
                check=True,
            )
            payload_int = json.loads(res_int.stdout)
            self.assertEqual(len(payload_int["intruders"]), 1)
            self.assertEqual(payload_int["intruders"][0]["attempt"], 2)
            self.assertNotIn("password", payload_int["intruders"][0])
            self.assertEqual(payload_int["intruders"][0]["deviceState"], "away")
            int_mode = stat.S_IMODE(os.stat(int_file).st_mode)
            self.assertEqual(int_mode, 0o600)

            res_clr = subprocess.run(
                [BT_BIN, "clear-intruders"],
                env=env,
                capture_output=True,
                text=True,
                check=True,
            )
            payload_clr = json.loads(res_clr.stdout)
            self.assertEqual(len(payload_clr["intruders"]), 0)

            # Test language setting across all 6 languages + auto + fallback
            for lang in ("ro", "en", "fr", "hu", "de", "es", "auto"):
                res_lang = subprocess.run(
                    [BT_BIN, "set", "language", lang],
                    env=env,
                    capture_output=True,
                    text=True,
                    check=True,
                )
                payload_lang = json.loads(res_lang.stdout)
                self.assertEqual(payload_lang["settings"]["language"], lang)

            res_invalid_lang = subprocess.run(
                [BT_BIN, "set", "language", "invalid_lang"],
                env=env,
                capture_output=True,
                text=True,
                check=True,
            )
            payload_invalid = json.loads(res_invalid_lang.stdout)
            self.assertEqual(payload_invalid["settings"]["language"], "ro")

    def test_i18n_catalogs_consistency(self):
        i18n_dir = os.path.join(ROOT_DIR, "i18n")
        expected_langs = ("ro", "en", "fr", "hu", "de", "es")
        catalogs = {}
        for lang in expected_langs:
            path = os.path.join(i18n_dir, f"{lang}.json")
            self.assertTrue(os.path.isfile(path), f"Missing translation file: {path}")
            with open(path, "r", encoding="utf-8") as fh:
                data = json.load(fh)
            self.assertIsInstance(data, dict)
            for req_key in ("setting.language", "lang.auto", "lock.intruderAttemptLabel", "lock.intruderNote1", "lock.intruderNote2", "lock.intruderNote3"):
                self.assertIn(req_key, data, f"Missing {req_key} in {lang}.json")
            catalogs[lang] = set(data.keys())

        base_keys = catalogs["ro"]
        for lang in expected_langs:
            self.assertEqual(catalogs[lang], base_keys, f"Key mismatch between ro.json and {lang}.json")

    def test_weather_icon_mapping(self):
        icon_day, key_day = self.bt.weather_icon_and_key(0, 1)
        self.assertEqual(key_day, "weather.clear")
        self.assertTrue(len(icon_day) > 0)

        icon_storm, key_storm = self.bt.weather_icon_and_key(95, 0)
        self.assertEqual(key_storm, "weather.storm")
        self.assertTrue(len(icon_storm) > 0)

    def test_bucharest_default_and_threat_intel_sanitization(self):
        self.assertEqual(self.bt.DEFAULT_SETTINGS["weatherCity"], "București")
        self.assertIn("bucurești", self.bt.KNOWN_CITY_COORDS)
        city_label, lat, lon = self.bt.KNOWN_CITY_COORDS["bucurești"]
        self.assertEqual(city_label, "București")
        self.assertAlmostEqual(lat, 44.4268, places=3)
        self.assertAlmostEqual(lon, 26.1025, places=3)

        with tempfile.TemporaryDirectory() as tmp:
            threat_file = os.path.join(tmp, "proximity-lock-threat-cache.json")
            os.environ["PROXIMITY_LOCK_THREAT_FILE"] = threat_file
            try:
                self.bt.atomic_write_json(
                    threat_file,
                    {
                        "infocon": "green\n<script>",
                        "c2Count": 5,
                        "c2Sample": "QakBot\n<img src=x>",
                        "c2Matches": 0,
                        "activeSockets": 12,
                        "socketSamples": ["142.251.127.84:443 [HTTPS]\n<script>"],
                        "topPorts": [
                            {
                                "port": 22,
                                "service": "SSH\r\n",
                                "records": 445070,
                                "sources": 11148,
                            }
                        ],
                        "advisories": [
                            {
                                "id": "CVE-2026-9999\r\n",
                                "severity": "critical",
                                "summary": "Test <img src=https://example.invalid/x> summary",
                            }
                        ],
                        "updatedAt": 123456,
                    },
                )
                loaded = self.bt.load_cached_threat_intel()
                self.assertIsNotNone(loaded)
                self.assertNotIn("\n", loaded["c2Sample"])
                self.assertEqual(loaded["advisories"][0]["severity"], "CRITICAL")
                self.assertEqual(loaded["advisories"][0]["id"], "CVE-2026-9999")
                self.assertEqual(loaded["topPorts"][0]["port"], 22)
                self.assertEqual(loaded["topPorts"][0]["service"], "SSH")
                self.assertNotIn("\n", loaded["socketSamples"][0])
            finally:
                os.environ.pop("PROXIMITY_LOCK_THREAT_FILE", None)

    def test_system_telemetry_collection(self):
        telemetry = self.bt.collect_system_telemetry()
        self.assertIsInstance(telemetry, dict)
        self.assertGreaterEqual(telemetry["cpuCores"], 1)
        self.assertGreaterEqual(telemetry["cpuPercent"], 1)
        self.assertLessEqual(telemetry["cpuPercent"], 100)
        self.assertGreater(telemetry["ramTotalGb"], 0)
        self.assertGreaterEqual(telemetry["ramPercent"], 1)
        self.assertLessEqual(telemetry["ramPercent"], 100)
        self.assertGreater(telemetry["diskTotalGb"], 0)
        self.assertTrue(len(telemetry["uptime"]) > 0)

    def test_fido2_status_and_settings(self):
        fido = self.bt.collect_fido2_status()
        self.assertIsInstance(fido, dict)
        self.assertIn("present", fido)
        self.assertIn("deviceName", fido)
        self.assertIn("pamConfigured", fido)
        self.assertIn("enrolled", fido)
        self.assertIn("configured", fido)
        self.assertTrue(self.bt.DEFAULT_SETTINGS["fidoEnabled"])
        self.assertTrue(self.bt.DEFAULT_SETTINGS["fidoLockOnUnplug"])
        self.assertFalse(self.bt.DEFAULT_SETTINGS["fidoRequirePhone"])


class TestSecurityHardening(unittest.TestCase):
    """Regresii pentru defectele din revizuirea de securitate (Faza 1)."""

    @classmethod
    def setUpClass(cls):
        cls.bt = load_proximity_lock_bt()

    def _env(self, tmp):
        env = dict(os.environ)
        for k, f in (
            ("PROXIMITY_LOCK_DEVICE_FILE", "device.json"),
            ("PROXIMITY_LOCK_SETTINGS_FILE", "settings.json"),
            ("PROXIMITY_LOCK_INTRUDERS_FILE", "intruders.json"),
            ("PROXIMITY_LOCK_JOURNAL_FILE", "journal.jsonl"),
            ("PROXIMITY_LOCK_BASELINE_FILE", "baseline.json"),
            ("PROXIMITY_LOCK_EVIDENCE_DIR", "evidence"),
            ("PROXIMITY_LOCK_WEATHER_FILE", "weather.json"),
            ("PROXIMITY_LOCK_THREAT_FILE", "threat.json"),
        ):
            env[k] = os.path.join(tmp, f)
        env["XDG_RUNTIME_DIR"] = tmp
        return env

    def test_intruder_entry_has_no_password_and_is_private(self):
        with tempfile.TemporaryDirectory() as tmp:
            env = self._env(tmp)
            env["PROXIMITY_LOCK_ATTEMPT"] = "parola-gresita-123"  # ignored: the helper has no password channel
            proc = subprocess.run([BT_BIN, "log-intruder", "4", "present"], env=env, capture_output=True, text=True, timeout=20)
            self.assertEqual(proc.returncode, 0, proc.stderr)
            path = env["PROXIMITY_LOCK_INTRUDERS_FILE"]
            with open(path, encoding="utf-8") as fh:
                raw = fh.read()
            self.assertNotIn("parola-gresita-123", raw)
            entry = json.loads(raw)["entries"][0]
            self.assertEqual((entry["attempt"], entry["deviceState"]), (4, "present"))
            self.assertEqual(stat.S_IMODE(os.stat(path).st_mode), 0o600)

    @staticmethod
    def _entries(env):
        with open(env["PROXIMITY_LOCK_INTRUDERS_FILE"], encoding="utf-8") as fh:
            return json.load(fh)["entries"]

    def _with_env(self, env, fn):
        saved = {k: os.environ.get(k) for k in env}
        os.environ.update({k: env[k] for k in env if k.startswith("PROXIMITY_LOCK_") or k == "XDG_RUNTIME_DIR"})
        try:
            return fn()
        finally:
            for k, v in saved.items():
                if v is None:
                    os.environ.pop(k, None)
                else:
                    os.environ[k] = v

    def _log(self, attempt, state="away"):
        buf = io.StringIO()
        with contextlib.redirect_stdout(buf):
            rc = self.bt.cmd_log_intruder(attempt, state)
        return rc, json.loads(buf.getvalue())

    def test_evidence_photo_attaches_by_stable_event_id(self):
        bt = self.bt
        with tempfile.TemporaryDirectory() as tmp:
            env = self._env(tmp)
            real = bt.proximity_evidence.capture_photo
            calls = []

            def run():
                bt.atomic_write_json(env["PROXIMITY_LOCK_SETTINGS_FILE"], {"intruderPhoto": True})
                rc1, first = self._log("2")
                rc2, second = self._log("2")  # same attempt number, different event
                self.assertEqual((rc1, rc2), (0, 0))
                self.assertGreater(second["intruderId"], first["intruderId"])

                def fake(device="auto", **kw):
                    calls.append(device)
                    return {"ok": True, "file": "x.jpg", "reason": ""}

                bt.proximity_evidence.capture_photo = fake
                with contextlib.redirect_stdout(io.StringIO()):
                    bt.cmd_capture_evidence("999")      # unknown id: no camera, no photo
                    bt.cmd_capture_evidence("abc")      # not an id
                    bt.cmd_capture_evidence("0")
                self.assertEqual(calls, [])
                self.assertFalse(any(e.get("photo") for e in self._entries(env)))
                with contextlib.redirect_stdout(io.StringIO()):
                    bt.cmd_capture_evidence(str(first["intruderId"]))  # the OLDER entry, not the newest
                by_id = {e["id"]: e for e in self._entries(env)}
                self.assertEqual(by_id[first["intruderId"]].get("photo"), "x.jpg")
                self.assertFalse(by_id[second["intruderId"]].get("photo"))
                with contextlib.redirect_stdout(io.StringIO()):
                    bt.cmd_capture_evidence(str(first["intruderId"]))  # already has one: no second photo
                self.assertEqual(len(calls), 1)

            try:
                self._with_env(env, run)
            finally:
                bt.proximity_evidence.capture_photo = real

    def test_clear_during_photo_is_not_undone_and_new_entry_is_not_lost(self):
        bt = self.bt
        with tempfile.TemporaryDirectory() as tmp:
            env = self._env(tmp)
            real = bt.proximity_evidence.capture_photo
            evidence = env["PROXIMITY_LOCK_EVIDENCE_DIR"]

            def run():
                bt.atomic_write_json(env["PROXIMITY_LOCK_SETTINGS_FILE"], {"intruderPhoto": True})
                _, first = self._log("1")
                os.makedirs(evidence, exist_ok=True)

                def fake_with(action):
                    def fake(device="auto", **kw):
                        action()  # happens while the camera is "busy", i.e. outside the lock
                        with open(os.path.join(evidence, "p.jpg"), "wb") as fh:
                            fh.write(b"x" * 600)
                        return {"ok": True, "file": "p.jpg", "reason": ""}
                    return fake

                # 1) Clear while the camera runs: the photo is dropped and the cleared entries do not come back.
                def clear():
                    with contextlib.redirect_stdout(io.StringIO()):
                        bt.cmd_clear_intruders()
                bt.proximity_evidence.capture_photo = fake_with(clear)
                buf = io.StringIO()
                with contextlib.redirect_stdout(buf):
                    bt.cmd_capture_evidence(str(first["intruderId"]))
                self.assertEqual(json.loads(buf.getvalue())["reason"], "not-attached")
                self.assertEqual(self._entries(env), [])
                self.assertFalse(os.path.exists(os.path.join(evidence, "p.jpg")))

                # 2) A newer failed unlock is logged while the camera runs: it survives and the photo lands on the right entry.
                _, older = self._log("1")
                newer = {}

                def log_newer():
                    newer.update(self._log("2")[1])
                bt.proximity_evidence.capture_photo = fake_with(log_newer)
                with contextlib.redirect_stdout(io.StringIO()):
                    bt.cmd_capture_evidence(str(older["intruderId"]))
                by_id = {e["id"]: e for e in self._entries(env)}
                self.assertEqual(set(by_id), {older["intruderId"], newer["intruderId"]})
                self.assertEqual(by_id[older["intruderId"]].get("photo"), "p.jpg")
                self.assertFalse(by_id[newer["intruderId"]].get("photo"))

            try:
                self._with_env(env, run)
            finally:
                bt.proximity_evidence.capture_photo = real

    def test_parallel_failed_unlocks_are_all_kept_with_unique_ids(self):
        with tempfile.TemporaryDirectory() as tmp:
            env = self._env(tmp)
            procs = [subprocess.Popen([BT_BIN, "log-intruder", str(n), "away"], env=env,
                                      stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True) for n in range(1, 11)]
            outs = [p.communicate(timeout=60) for p in procs]
            self.assertTrue(all(p.returncode == 0 for p in procs), [o[1] for o in outs])
            entries = self._entries(env)
            self.assertEqual(sorted(e["attempt"] for e in entries), list(range(1, 11)))
            self.assertEqual(len({e["id"] for e in entries}), 10)

    def test_failed_log_write_reports_no_id_and_takes_no_photo(self):
        bt = self.bt
        with tempfile.TemporaryDirectory() as tmp:
            env = self._env(tmp)
            real_write = bt.atomic_write_json

            def run():
                def boom(*a, **kw):
                    raise OSError("disk full")

                bt.atomic_write_json = boom
                rc, out = self._log("3")
                self.assertEqual(rc, 1)
                self.assertEqual(out, {"ok": False, "intruderId": 0})
                self.assertFalse(os.path.exists(env["PROXIMITY_LOCK_INTRUDERS_FILE"]))

            try:
                self._with_env(env, run)
            finally:
                bt.atomic_write_json = real_write

    def test_unknown_rssi_is_fail_closed(self):
        m = self.bt.normalize_rssi_metrics(None, None, "BR/EDR", True)
        self.assertFalse(m["rssiKnown"])
        self.assertEqual(m["signalPercent"], 0)
        self.assertEqual(m["proximityZone"], "unknown")
        for raw, link in ((-1, "BR/EDR"), (-55, "LE"), (-90, "LE")):
            self.assertTrue(self.bt.normalize_rssi_metrics(raw, None, link, True)["rssiKnown"])

    def _status_with(self, tmp, hci_rssi):
        bt = self.bt
        addr = "AA:BB:CC:DD:EE:FF"
        uuids = ["0000110a-0000-1000-8000-00805f9b34fb"]
        fp = bt.compute_device_fingerprint(addr, "public", "usb:v1d6bp0246d0001", 0x5A020C, uuids)
        os.environ["PROXIMITY_LOCK_DEVICE_FILE"] = os.path.join(tmp, "device.json")
        os.environ["PROXIMITY_LOCK_SETTINGS_FILE"] = os.path.join(tmp, "settings.json")
        bt.atomic_write_json(os.environ["PROXIMITY_LOCK_DEVICE_FILE"], {
            "address": addr, "name": "Test", "addressType": "public", "fingerprint": fp})
        objects = {
            "/org/bluez/hci0": {"org.bluez.Adapter1": {"Powered": True, "Address": "11:22:33:44:55:66"}},
            "/org/bluez/hci0/dev_AA": {"org.bluez.Device1": {
                "Address": addr, "Alias": "Test", "Paired": True, "Bonded": True, "Trusted": True,
                "Connected": True, "AddressType": "public", "Modalias": "usb:v1d6bp0246d0001",
                "Class": 0x5A020C, "UUIDs": uuids}},
        }
        hci = {"hciConnected": True, "hciAuthenticated": True, "hciEncrypted": True, "hciSecure": False,
               "hciHandle": 1, "hciLinkType": "BR/EDR", "linkMode": 6, "linkModeHex": "0x0006",
               "authType": 0, "hciRssi": hci_rssi, "l2capReachable": True, "l2capRttMs": 5.0}
        orig = (bt.get_bluez_managed_objects, bt.query_hci_security_and_rssi,
                bt.collect_system_telemetry, bt.collect_fido2_status)
        bt.get_bluez_managed_objects = lambda: objects
        bt.query_hci_security_and_rssi = lambda *a, **k: hci
        bt.collect_system_telemetry = lambda: {}
        bt.collect_fido2_status = lambda: {}
        try:
            return bt.collect_status()["enrolled"]
        finally:
            (bt.get_bluez_managed_objects, bt.query_hci_security_and_rssi,
             bt.collect_system_telemetry, bt.collect_fido2_status) = orig
            os.environ.pop("PROXIMITY_LOCK_DEVICE_FILE", None)
            os.environ.pop("PROXIMITY_LOCK_SETTINGS_FILE", None)

    def test_unlock_denied_when_rssi_unknown_but_allowed_when_near(self):
        with tempfile.TemporaryDirectory() as tmp:
            unknown = self._status_with(tmp, None)
            self.assertTrue(unknown["cryptoVerified"])
            self.assertFalse(unknown["rssiKnown"])
            self.assertFalse(unknown["unlockSignalOk"], "RSSI necunoscut NU are voie sa deblocheze")
            self.assertFalse(unknown["distanceWeak"], "fara RSSI nu declaram 'departe' (evita bucle de blocare)")
        with tempfile.TemporaryDirectory() as tmp:
            near = self._status_with(tmp, -1)
            self.assertTrue(near["rssiKnown"])
            self.assertTrue(near["unlockSignalOk"])

    def test_threat_intel_never_fabricates_when_offline(self):
        bt = self.bt
        with tempfile.TemporaryDirectory() as tmp:
            os.environ["PROXIMITY_LOCK_THREAT_FILE"] = os.path.join(tmp, "threat.json")
            orig = (bt.safe_https_json, bt.safe_https_json_any, bt.inspect_local_active_sockets)
            bt.safe_https_json = lambda *a, **k: None
            bt.safe_https_json_any = lambda *a, **k: None
            bt.inspect_local_active_sockets = lambda: (0, [], [])
            try:
                t = bt.fetch_and_cache_threat_intel(force=True)
            finally:
                bt.safe_https_json, bt.safe_https_json_any, bt.inspect_local_active_sockets = orig
                os.environ.pop("PROXIMITY_LOCK_THREAT_FILE", None)
            self.assertEqual(t["status"], "offline")
            self.assertEqual(t["infocon"], "unknown")
            self.assertEqual(t["topPorts"], [])
            self.assertEqual(t["advisories"], [])
            self.assertEqual(t["c2Sample"], "")
            self.assertEqual(t["feeds"], {"sans": False, "github": False, "feodo": False})


if __name__ == "__main__":
    unittest.main()
