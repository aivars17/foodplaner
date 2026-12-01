#!/usr/bin/env python3
"""Google Play pre-submit checks for the release AAB (Trello #19).

Only the Python standard library is used, so it runs on a plain CI runner.

    play_checks.py manifest <manifest.xml>    # output of `bundletool dump manifest`
    play_checks.py config <bundle-config>     # output of `bundletool dump config`
    play_checks.py native <app.aab>           # 16 KB page size + 64-bit native libs
    play_checks.py lint <lint-results.xml>    # Play Policy Insights findings
    play_checks.py nsc <network_security_config.xml>

Each command prints GitHub annotations (::error:: / ::warning::), appends a
short section to $GITHUB_STEP_SUMMARY when it is set, and exits 1 on failure.
"""

from __future__ import annotations

import os
import re
import struct
import sys
import xml.etree.ElementTree as ET
import zipfile
from pathlib import PurePosixPath

# --- Policy ---------------------------------------------------------------

# Play requires targetSdk 36 for new apps and updates from 2026-08-31.
MIN_TARGET_SDK = 36

# Components allowed to be exported. Anything else that ends up exported in
# the merged manifest (e.g. pulled in by a plugin) fails the check until it
# is reviewed and added here.
EXPORTED_ALLOWLIST = {
    "com.foodplaner.foodplaner.MainActivity",
    # AndroidX (via Flutter): baseline profile installer, callable only by
    # holders of android.permission.DUMP (adb / system).
    "androidx.profileinstaller.ProfileInstallReceiver",
}

# 16 KB page size: every LOAD segment of 64-bit native libraries must be
# aligned to at least 2**14.
MIN_PAGE_ALIGN = 1 << 14
ABIS_64 = {"arm64-v8a", "x86_64"}
ABI_PAIRS = {"armeabi-v7a": "arm64-v8a", "x86": "x86_64"}

ANDROID_NS = "http://schemas.android.com/apk/res/android"
COMPONENT_TAGS = ("activity", "activity-alias", "service", "receiver", "provider")


# --- Output helpers -------------------------------------------------------

class Report:
    def __init__(self, title: str):
        self.title = title
        self.errors: list[str] = []
        self.warnings: list[str] = []
        self.info: list[str] = []

    def error(self, msg: str) -> None:
        self.errors.append(msg)
        print(f"::error title={self.title}::{msg}")

    def warning(self, msg: str) -> None:
        self.warnings.append(msg)
        print(f"::warning title={self.title}::{msg}")

    def note(self, msg: str) -> None:
        self.info.append(msg)
        print(msg)

    def finish(self) -> int:
        status = "❌" if self.errors else ("⚠️" if self.warnings else "✅")
        lines = [f"### {status} {self.title}", ""]
        lines += [f"- ❌ {m}" for m in self.errors]
        lines += [f"- ⚠️ {m}" for m in self.warnings]
        lines += [f"- {m}" for m in self.info]
        summary = os.environ.get("GITHUB_STEP_SUMMARY")
        if summary:
            with open(summary, "a", encoding="utf-8") as fh:
                fh.write("\n".join(lines) + "\n\n")
        return 1 if self.errors else 0


def attr(el: ET.Element, name: str) -> str | None:
    return el.get(f"{{{ANDROID_NS}}}{name}")


def is_true(value: str | None) -> bool:
    return (value or "").strip().lower() == "true"


# --- manifest -------------------------------------------------------------

def check_manifest(text: str) -> Report:
    r = Report("Play: galutinis manifestas")
    # bundletool may print a header line before the XML.
    start = text.find("<manifest")
    if start < 0:
        r.error("Nerastas <manifest> bundletool išvestyje")
        return r
    root = ET.fromstring(text[start:])
    package = root.get("package", "")

    uses_sdk = root.find("uses-sdk")
    target = attr(uses_sdk, "targetSdkVersion") if uses_sdk is not None else None
    if target is None or not target.isdigit():
        r.error(f"Nerastas targetSdkVersion (gauta: {target!r})")
    elif int(target) < MIN_TARGET_SDK:
        r.error(f"targetSdk {target} < {MIN_TARGET_SDK} (Play reikalavimas nuo 2026-08-31)")
    else:
        r.note(f"targetSdk {target}")

    app = root.find("application")
    if app is None:
        r.error("Nerastas <application>")
        return r
    for flag in ("debuggable", "testOnly"):
        if is_true(attr(app, flag)):
            r.error(f'application android:{flag}="true" — Play tokio AAB nepriims')
    if is_true(attr(app, "usesCleartextTraffic")):
        r.error(
            'application android:usesCleartextTraffic="true". Vietinio tinklo '
            "išimtis turi būti network_security_config, ne manifeste"
        )

    exported = []
    for tag in COMPONENT_TAGS:
        for el in app.iter(tag):
            if not is_true(attr(el, "exported")):
                continue
            name = attr(el, "name") or "?"
            if name.startswith("."):
                name = package + name
            guard = attr(el, "permission")
            exported.append(f"{name} ({guard})" if guard else name)
            if name not in EXPORTED_ALLOWLIST:
                r.error(
                    f'{tag} {name} exported="true", bet jo nėra baltajame sąraše '
                    "(tool/ci/play_checks.py EXPORTED_ALLOWLIST)"
                )
    r.note("exported: " + (", ".join(sorted(exported)) or "nėra"))

    perms = sorted(
        attr(p, "name") or "?"
        for tag in ("uses-permission", "uses-permission-sdk-23")
        for p in root.iter(tag)
    )
    r.note("leidimai: " + (", ".join(perms) or "nėra"))
    return r


# --- bundle config --------------------------------------------------------

def check_config(text: str) -> Report:
    r = Report("Play: 16 KB puslapiai (bundle config)")
    if re.search(r"PAGE_ALIGNMENT_(16K|64K)", text):
        r.note("bundle config: " + re.search(r"PAGE_ALIGNMENT_\w+", text).group(0))
    else:
        found = re.search(r"PAGE_ALIGNMENT_\w+", text)
        r.error(
            "bundletool dump config nerodo PAGE_ALIGNMENT_16K"
            + (f" (yra {found.group(0)})" if found else "")
        )
    return r


# --- native libraries -----------------------------------------------------

def elf_load_aligns(data: bytes) -> list[int]:
    """Returns p_align of every PT_LOAD segment of an ELF file."""
    if data[:4] != b"\x7fELF":
        raise ValueError("ne ELF failas")
    is64 = data[4] == 2
    end = "<" if data[5] == 1 else ">"
    if is64:
        phoff = struct.unpack_from(end + "Q", data, 0x20)[0]
        phentsize, phnum = struct.unpack_from(end + "HH", data, 0x36)
        align_off, align_fmt = 0x30, "Q"
    else:
        phoff = struct.unpack_from(end + "I", data, 0x1C)[0]
        phentsize, phnum = struct.unpack_from(end + "HH", data, 0x2A)
        align_off, align_fmt = 0x1C, "I"
    aligns = []
    for i in range(phnum):
        off = phoff + i * phentsize
        p_type = struct.unpack_from(end + "I", data, off)[0]
        if p_type == 1:  # PT_LOAD
            aligns.append(struct.unpack_from(end + align_fmt, data, off + align_off)[0])
    return aligns


def check_native(aab_path: str) -> Report:
    r = Report("Play: native bibliotekos (16 KB, 64-bit)")
    libs: dict[str, set[str]] = {}
    with zipfile.ZipFile(aab_path) as aab:
        for info in aab.infolist():
            parts = PurePosixPath(info.filename).parts
            # <module>/lib/<abi>/<name>.so
            if len(parts) != 4 or parts[1] != "lib" or not parts[3].endswith(".so"):
                continue
            module, _, abi, name = parts
            libs.setdefault(abi, set()).add(name)
            if abi not in ABIS_64:
                continue
            try:
                aligns = elf_load_aligns(aab.read(info))
            except (ValueError, struct.error) as exc:
                r.error(f"{info.filename}: {exc}")
                continue
            bad = [a for a in aligns if a < MIN_PAGE_ALIGN]
            if bad:
                r.error(
                    f"{module}/lib/{abi}/{name}: LOAD align {min(bad)} < 2**14 "
                    "(nepalaiko 16 KB puslapių)"
                )

    if not libs:
        r.note("native bibliotekų nėra")
        return r
    for abi32, abi64 in ABI_PAIRS.items():
        missing = libs.get(abi32, set()) - libs.get(abi64, set())
        if missing:
            r.error(f"{abi32} turi, bet {abi64} neturi: {', '.join(sorted(missing))}")
    for abi in sorted(libs):
        r.note(f"{abi}: {', '.join(sorted(libs[abi]))}")
    return r


# --- lint -----------------------------------------------------------------

def check_lint(xml_path: str) -> Report:
    """Fails on every Play Policy Insights finding and on lint Error/Fatal.

    Play Policy Insights are warnings in Android Studio. The app currently
    needs none of the sensitive permissions/APIs they look at, so any finding
    means something new that needs a human decision; that is why all of them
    are treated as errors here.
    """
    r = Report("Play: Policy Insights lint")
    root = ET.parse(xml_path).getroot()
    issues = root.findall("issue")

    def where(issue: ET.Element) -> str:
        loc = issue.find("location")
        if loc is None:
            return "?"
        return f"{loc.get('file')}:{loc.get('line', '?')}"

    policy = 0
    counts: dict[str, int] = {}
    for i in issues:
        severity = i.get("severity") or "?"
        counts[severity] = counts.get(severity, 0) + 1
        text = f"{i.get('id')} ({severity}) {where(i)}: {i.get('message')}"
        if re.search(r"play.?policy|policy.?insight", f"{i.get('category')} {i.get('id')}", re.I):
            policy += 1
            r.error("Play Policy: " + text)
        elif severity in ("Error", "Fatal"):
            r.error(text)
        elif len(r.info) < 20:
            r.note(text)
    r.note(
        f"Play Policy radiniai: {policy}; visi lint radiniai: "
        + (", ".join(f"{k} {v}" for k, v in sorted(counts.items())) or "nėra")
    )
    return r


# --- network security config ----------------------------------------------

def check_nsc(xml_path: str) -> Report:
    r = Report("Play: network security config")
    root = ET.parse(xml_path).getroot()
    base = root.find("base-config")
    if base is not None and is_true(base.get("cleartextTrafficPermitted")):
        r.warning(
            "base-config leidžia http į bet kurį adresą. Ollama ir sinchronizacijos "
            "serveris LAN'e pasiekiami per http, todėl kol kas paliekama"
        )
    else:
        r.note("http leidžiamas tik domain-config išimtims")
    return r


def main(argv: list[str]) -> int:
    if len(argv) != 3:
        print(__doc__)
        return 2
    cmd, path = argv[1], argv[2]
    if cmd == "manifest":
        with open(path, encoding="utf-8") as fh:
            report = check_manifest(fh.read())
    elif cmd == "config":
        with open(path, encoding="utf-8") as fh:
            report = check_config(fh.read())
    elif cmd == "native":
        report = check_native(path)
    elif cmd == "lint":
        report = check_lint(path)
    elif cmd == "nsc":
        report = check_nsc(path)
    else:
        print(__doc__)
        return 2
    return report.finish()


if __name__ == "__main__":
    sys.exit(main(sys.argv))
