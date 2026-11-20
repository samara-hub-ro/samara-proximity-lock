#!/usr/bin/env python3
"""Tests for PostureModel.js (pure logic of the Presence Halo), run with node."""

import json
import os
import shutil
import subprocess
import unittest

ROOT_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MODEL = os.path.join(ROOT_DIR, "PostureModel.js")

SAMPLE = {
    "categories": [
        {"id": "net", "rows": [
            {"g": "connections", "id": "proc:vivaldi", "label": "vivaldi", "status": "ok", "value": "12", "vcode": "known"},
            {"g": "connections", "id": "proc:evil", "label": "evil", "status": "warn", "value": "2", "vcode": "new"},
            {"g": "checks", "id": "c2", "label": "Botnet command servers", "status": "ok", "value": "0 of 4", "vcode": "clean"}]},
        {"id": "def", "rows": [
            {"g": "protection", "id": "firewall", "label": "Firewall", "status": "ok", "value": "ufw", "vcode": "active"},
            {"g": "protection", "id": "secureboot", "label": "Secure Boot", "status": "info", "value": "off", "vcode": ""},
            {"g": "updates", "id": "audit", "label": "CVE", "status": "na", "value": "", "vcode": "missing"}]},
        {"id": "exp", "rows": [
            {"g": "world", "id": "tcp:3306", "label": "Port 3306 (mariadbd)", "status": "bad", "value": "world", "vcode": "exposed"}]},
        {"id": "dev", "rows": [
            {"g": "usb", "id": "usb:0951:1666", "label": "Kingston DataTraveler", "status": "warn", "value": "0951:1666", "vcode": "new"},
            {"g": "usb", "id": "usb:1050:0407", "label": "Yubico YubiKey", "status": "ok", "value": "1050:0407", "vcode": "known"}]},
        {"id": "priv", "rows": [{"g": "devices", "id": "mic", "label": "Microphone", "status": "na", "value": "", "vcode": ""}]},
    ],
    "vitals": {
        "gpus": [{"vendor": "nvidia", "name": "NVIDIA GeForce RTX 4050 Laptop GPU", "pct": 36, "tempC": 42, "powerW": 7.95, "state": "active"},
                 {"vendor": "amd", "name": "AMD GPU", "pct": 7, "tempC": 49, "powerW": None, "state": "active"}],
        "disks": [{"name": "nvme0", "tempC": 40}, {"name": "nvme1", "tempC": 48}],
        "battery": {"pct": 87, "ac": True, "watts": None},
    },
}

STRINGS_JS = """
var strings = { map: {"posture.check.firewall": "Paravan de protectie", "posture.val.active": "activ", "posture.group.usb": "USB", "posture.cat.def": "Aparare"},
  t: function (k, f) { return this.map[k] !== undefined ? this.map[k] : (f !== undefined ? f : k) } };
"""


def run_node(script):
    with open(MODEL, encoding="utf-8") as f:
        src = f.read().replace(".pragma library", "")
    program = "const PM = (function(){" + src + "; return {ORDER:ORDER,rank:rank,tone:tone,haloTone:haloTone,categories:categories," \
        "slotIds:slotIds,categoryStatus:categoryStatus,counts:counts,problems:problems,spotlight:spotlight,rowLabel:rowLabel," \
        "rowValue:rowValue,flatRows:flatRows,zoneFromPercent:zoneFromPercent,vitals:vitals,absence:absence,formatMinutes:formatMinutes," \
        "hitSector:hitSector,canAck:canAck,ackCount:ackCount,detailsAllowed:detailsAllowed,effectiveContext:effectiveContext};})();\n" \
        "const SAMPLE = " + json.dumps(SAMPLE) + ";\n" + STRINGS_JS + script
    proc = subprocess.run(["node", "-e", program], capture_output=True, text=True, timeout=30)
    if proc.returncode != 0:
        raise AssertionError(proc.stderr or proc.stdout)
    return json.loads(proc.stdout) if proc.stdout.strip() else None


@unittest.skipUnless(shutil.which("node"), "node is not installed")
class TestPostureModel(unittest.TestCase):
    def test_categories_follow_the_canonical_order_and_na_rows_are_hidden(self):
        r = run_node("console.log(JSON.stringify({order: PM.categories(SAMPLE).map(c => c.id), "
                     "def: PM.categoryStatus(SAMPLE.categories[1]), priv: PM.categoryStatus(SAMPLE.categories[4]), "
                     "counts: PM.counts(SAMPLE.categories[1])}))")
        self.assertEqual(r["order"], ["def", "dev", "exp", "net", "priv"])
        self.assertEqual(r["def"], "ok", "'info' and 'na' rows never raise the sector colour")
        self.assertEqual(r["priv"], "na", "a sector with only unavailable rows is neutral")
        self.assertEqual(r["counts"]["total"], 2)

    def test_problems_are_sorted_most_urgent_first_and_win_the_spotlight(self):
        r = run_node("const p = PM.problems(SAMPLE); const s0 = PM.spotlight(SAMPLE, 0); const s1 = PM.spotlight(SAMPLE, 1);"
                     "console.log(JSON.stringify({ids: p.map(x => x.row.id), first: s0.row.id, second: s1.row.id, calm: s0.calm, more: s0.more}))")
        self.assertEqual(r["ids"][0], "tcp:3306", "bad before warn")
        self.assertEqual(r["first"], "tcp:3306")
        self.assertNotEqual(r["second"], "tcp:3306", "focus rotates through the problems")
        self.assertFalse(r["calm"])
        self.assertEqual(r["more"], 2)

    def test_spotlight_is_calm_when_everything_is_fine(self):
        r = run_node("const calm = {categories: [SAMPLE.categories[1]]}; const s = PM.spotlight(calm, 0);"
                     "console.log(JSON.stringify({calm: s.calm, cat: s.catId, none: PM.spotlight(null, 0).calm}))")
        self.assertEqual((r["calm"], r["cat"], r["none"]), (True, "def", True))

    def test_translation_falls_back_to_the_engine_text(self):
        r = run_node("const rows = SAMPLE.categories[1].rows; "
                     "console.log(JSON.stringify({tr: PM.rowLabel(strings, rows[0]), val: PM.rowValue(strings, rows[0]), "
                     "fallback: PM.rowLabel(strings, rows[1]), noVcode: PM.rowValue(strings, rows[1]), noCatalog: PM.rowLabel(null, rows[0]), "
                     "unknownWord: PM.rowValue(strings, {value: '3', vcode: 'zzz'})}))")
        self.assertEqual(r["tr"], "Paravan de protectie")
        self.assertEqual(r["val"], "ufw · activ", "data and translated state are shown together")
        self.assertEqual(r["unknownWord"], "3", "a state word without a translation is dropped, never shown raw")
        self.assertEqual(r["fallback"], "Secure Boot")
        self.assertEqual(r["noVcode"], "off")
        self.assertEqual(r["noCatalog"], "Firewall")

    def test_popup_rows_are_grouped_and_na_is_dropped(self):
        r = run_node("console.log(JSON.stringify(PM.flatRows(strings, SAMPLE.categories[1])))")
        self.assertEqual([x["type"] for x in r], ["group", "row", "row"])
        self.assertEqual(len([x for x in r if x["type"] == "row"]), 2, "the unavailable CVE row is not listed")

    def test_which_alerts_the_owner_can_mark_as_seen(self):
        r = run_node("const net = SAMPLE.categories[0], exp = SAMPLE.categories[2], dev = SAMPLE.categories[3], def = SAMPLE.categories[1];"
                     "const flat = (c, s) => PM.flatRows(strings, c, s).filter(x => x.type === 'row');"
                     "console.log(JSON.stringify({ net: flat(net).map(x => [x.id, x.canAck]), exp: flat(exp).map(x => x.canAck), dev: flat(dev).map(x => x.canAck), "
                     "def: flat(def).map(x => x.canAck), count: PM.ackCount(strings, dev), "
                     "seen: flat(dev, {'usb:0951:1666': true}).map(x => [x.status, x.canAck, x.seen]), "
                     "cfg: PM.canAck('cfg', {id: '/etc/pam.d/x', status: 'warn'}), c2: PM.canAck('net', {id: 'c2', status: 'bad'}), "
                     "ok: PM.canAck('dev', {id: 'usb:1', status: 'ok'}), unnamed: PM.canAck('net', {id: 'proc:?', status: 'warn'})}))")
        self.assertEqual(r["net"], [["proc:vivaldi", False], ["proc:evil", True], ["c2", False]], "a clean botnet check is not an alert, and a match could never be waved away")
        self.assertEqual(r["exp"], [True])
        self.assertEqual(r["dev"], [True, False])
        self.assertEqual(r["def"], [False, False])
        self.assertEqual(r["count"], 1)
        self.assertEqual(r["seen"][0], ["ok", False, True], "after 'seen' the row looks normal at once")
        self.assertEqual((r["cfg"], r["c2"], r["ok"], r["unnamed"]), (True, False, False, False))

    def test_hit_testing_finds_the_sector_under_the_pointer(self):
        r = run_node("console.log(JSON.stringify({top: PM.hitSector(100, 8, 200, 200, 7), centre: PM.hitSector(100, 100, 200, 200, 7), "
                     "outside: PM.hitSector(100, -40, 200, 200, 7), right: PM.hitSector(192, 100, 200, 200, 4), none: PM.hitSector(100, 8, 200, 200, 0)}))")
        self.assertEqual(r["top"], 0)
        self.assertEqual(r["centre"], -1, "the middle of the halo is not a sector")
        self.assertEqual(r["outside"], -1)
        self.assertEqual(r["right"], 1)
        self.assertEqual(r["none"], -1)

    def test_details_are_shown_only_to_the_verified_owner(self):
        r = run_node("const d = PM.detailsAllowed; console.log(JSON.stringify([d(true, true, 'home'), d(false, true, 'home'), "
                     "d(false, false, 'home'), d(true, false, 'public'), d(true, true, 'public'), PM.effectiveContext('auto'), PM.effectiveContext('public')]))")
        self.assertEqual(r, [True, False, True, False, False, "home", "public"])

    def test_hardware_line_from_real_shaped_data(self):
        r = run_node("console.log(JSON.stringify(PM.vitals(strings, SAMPLE, {cpuPercent: 12.4, cpuTempC: 57, ramUsedGb: 17, ramTotalGb: 30.5})))")
        d = {p["label"]: p["value"] for p in r}
        self.assertEqual(d["CPU"], "12% 57°")
        self.assertEqual(d["RTX 4050"], "36% 42° 8 W")
        self.assertEqual(d["iGPU"], "7% 49°")
        self.assertEqual(d["NVMe"], "40° / 48°")
        self.assertEqual(d["RAM"], "17 / 30.5 GB")
        self.assertEqual(d["AC"], "87%")

    def test_hardware_line_degrades_without_sensors(self):
        r = run_node("console.log(JSON.stringify([PM.vitals(strings, null, null), PM.vitals(strings, {vitals:{gpus:[{vendor:'nvidia',name:'X',state:'sleeping'}],disks:[],battery:null}}, null)]))")
        self.assertEqual(r[0], [])
        self.assertEqual(r[1][0]["value"], "idle", "a sleeping GPU is shown as idle, never woken")

    def test_absence_report_counts(self):
        r = run_node("console.log(JSON.stringify(PM.absence(SAMPLE, 3)))")
        self.assertEqual((r["attempts"], r["usb"], r["ports"], r["apps"], r["any"]), (3, 1, 1, 1, True))
        quiet = run_node("console.log(JSON.stringify(PM.absence({categories: [SAMPLE.categories[1]]}, 0)))")
        self.assertFalse(quiet["any"])

    def test_zones_and_formatting(self):
        r = run_node("console.log(JSON.stringify([PM.zoneFromPercent(90, true), PM.zoneFromPercent(60, true), PM.zoneFromPercent(40, true), "
                     "PM.zoneFromPercent(10, true), PM.zoneFromPercent(90, false), PM.zoneFromPercent(0, true), PM.formatMinutes(23*60000), PM.formatMinutes(125*60000)]))")
        self.assertEqual(r, ["near", "medium", "far", "very_far", "unknown", "unknown", "23 min", "2 h 5 min"])


if __name__ == "__main__":
    unittest.main()
