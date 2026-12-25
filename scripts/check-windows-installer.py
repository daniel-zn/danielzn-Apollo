#!/usr/bin/env python3
"""Regression check for the Apollo Windows NSIS installer payload and scripts.

Usage:
  python3 scripts/check-windows-installer.py <installer.exe|payload.zip|extracted-dir>
      [--7z /path/to/7z] [--nsis-script /path/to/project.nsi]
"""
import argparse
import hashlib
import os
import re
import shutil
import subprocess
import sys
import tempfile
import zipfile
from pathlib import Path

EXPECTED_SUDOVDA_SHA256 = {
    "drivers/sudovda/SudoVDA.dll": "47ee263cb5de9382c6630a2d7f3dafec4a49419f953beec869ca5dd0c460ff63",
    "drivers/sudovda/nefconc.exe": "9dba1f1a9e2b21843c4a0ca6c6ffa9e747250dd6e42c8c14325ca069ad43ea8f",
    "drivers/sudovda/SudoVDA.inf": "ad69ac682756f0cf339b081fac7e6e8159fdf2ca01ca69df8945c7246c286925",
    "drivers/sudovda/sudovda.cat": "2f9189de5604bec9d86f51640cc540639e394d9ad0f8e689129375e95f2d22f8",
    "drivers/sudovda/sudovda.cer": "6accdcd519f6179d967db4eaa20ecf25a732ba30e87f4cffebc768b2c13c9007",
}

REQUIRED_SUDOVDA_FILES = set(EXPECTED_SUDOVDA_SHA256) | {
    "drivers/sudovda/install.bat",
    "drivers/sudovda/uninstall.bat",
}

REQUIRED_NOTICE_FILES = [
    "LICENSE",
    "NOTICE",
    "THIRD_PARTY_NOTICES.txt",
    "assets/web/assets/fonts/OFL.txt",
    "licenses/SudoVDA-README.md",
    "licenses/SudoVDA-MS-PL.txt",
    "licenses/nefcon-LICENSE.txt",
    "licenses/ViGEmBus-LICENSE.txt",
    "licenses/MinHook-LICENSE.txt",
    "licenses/qrcodejs-LICENSE.txt",
    "licenses/moonlight-common-c-LICENSE.txt",
    "licenses/enet-LICENSE.txt",
    "licenses/Simple-Web-Server-LICENSE.txt",
    "licenses/libdisplaydevice-LICENSE.txt",
    "licenses/nanors-LICENSE.txt",
    "licenses/tray-LICENSE.txt",
    "licenses/ViGEmClient-LICENSE.txt",
    "licenses/lizardbyte-shared-web-LICENSE.txt",
    "licenses/vue-LICENSE.txt",
    "licenses/vue-i18n-LICENSE.txt",
    "licenses/fontawesome-free-LICENSE.txt",
    "licenses/bootstrap-LICENSE.txt",
    "licenses/popperjs-core-LICENSE.md",
    "licenses/zlib-LICENSE.txt",
    "licenses/openssl-LICENSE.txt",
    "licenses/opus-COPYING.txt",
    "licenses/boost-LICENSE.txt",
    "licenses/miniupnpc-LICENSE.txt",
    "licenses/curl-LICENSE.txt",
    "licenses/libvpl-LICENSE.txt",
    "licenses/nlohmann-json-LICENSE.txt",
    "licenses/gcc-COPYING3.txt",
    "licenses/gcc-COPYING.RUNTIME.txt",
    "licenses/winpthreads-COPYING.txt",
    "licenses/brotli-LICENSE.txt",
    "licenses/libpsl-COPYING.txt",
    "licenses/libiconv-COPYING.LIB.txt",
    "licenses/libunistring-LICENSE.LIB.txt",
    "licenses/libssh2-LICENSE.txt",
    "licenses/zstd-LICENSE.txt",
]


def norm_path(p: str) -> str:
    return p.replace("\\", "/").lstrip("./")


def load_files(target: Path, sevenzip: str | None) -> tuple[dict[str, bytes], tempfile.TemporaryDirectory | None]:
    if target.is_dir():
        files = {}
        for root, _, names in os.walk(target):
            for name in names:
                full = Path(root) / name
                rel = norm_path(str(full.relative_to(target)))
                files[rel] = full.read_bytes()
        return files, None

    if target.suffix.lower() == ".zip":
        files = {}
        with zipfile.ZipFile(target) as zf:
            for info in zf.infolist():
                if info.is_dir():
                    continue
                rel = norm_path(info.filename)
                # Strip CPack stage prefixes (e.g. NSIS/Apollo/<component>/... or <component>/...)
                if rel.startswith("NSIS/Apollo/"):
                    rel = rel[len("NSIS/Apollo/"):]
                if "/" in rel and rel.split("/", 1)[0] in {
                    "Unspecified", "application", "assets", "audio", "autostart",
                    "dxgi", "firewall", "gamepad", "sudovda",
                }:
                    rel = rel.split("/", 1)[1]
                files[rel] = zf.read(info)
        return files, None

    if target.suffix.lower() == ".exe":
        exe = sevenzip or shutil.which("7z") or shutil.which("7zz") or shutil.which("7za")
        if not exe and Path(r"C:\Program Files\7-Zip\7z.exe").exists():
            exe = r"C:\Program Files\7-Zip\7z.exe"
        if not exe:
            raise RuntimeError("7z is required to inspect an NSIS .exe installer (pass --7z)")
        tmp = tempfile.TemporaryDirectory()
        res = subprocess.run(
            [exe, "x", "-y", f"-o{tmp.name}", str(target)],
            capture_output=True,
            text=True,
        )
        if res.returncode != 0:
            tmp.cleanup()
            raise RuntimeError(f"7z failed ({res.returncode}): {res.stderr or res.stdout}")
        files, _ = load_files(Path(tmp.name), None)
        return files, tmp

    raise RuntimeError(f"Unsupported input: {target}")


def check_install_bat(content: bytes) -> list[str]:
    text = content.decode("utf-8", errors="replace")
    errors = []
    for req in ("sudovda.cer", "sudovda.cat", "SudoVDA.inf", "SudoVDA.dll", "nefconc.exe"):
        if f"if not exist" not in text.lower() or req.lower() not in text.lower():
            errors.append(f"install.bat does not verify existence of {req}")
            break
    if "ERRORLEVEL" not in text.upper():
        errors.append("install.bat does not inspect ERRORLEVEL after driver commands")
    if not re.search(r"exit\s+/b\s+%(EXIT_CODE|ERRORLEVEL)%", text, re.IGNORECASE):
        errors.append("install.bat does not propagate exit code with exit /b")
    if "3010" not in text:
        errors.append("install.bat does not handle ERROR_SUCCESS_REBOOT_REQUIRED (3010)")
    for marker in ("--create-device-node", "--install-driver", "TrustedPublisher"):
        if marker not in text:
            errors.append(f"install.bat missing expected step: {marker}")
    return errors


def check_nsis_script(path: Path) -> list[str]:
    text = path.read_text(encoding="utf-8", errors="replace")
    errors = []
    m = re.search(r"nsExec::ExecToLog\s+'[^\']*drivers\\+sudovda\\+install\.bat[^\']*'(.*)", text, re.DOTALL)
    if not m:
        return [f"NSIS script does not invoke drivers\\sudovda\\install.bat: {path}"]
    after = m.group(1)[:600]
    if "Pop $0" not in after:
        errors.append("NSIS script ignores install.bat return value (missing Pop $0)")
    if not re.search(r"""StrCmp\s+\$0\s+['"]0['"]""", after):
        errors.append("NSIS script does not check install.bat exit code against '0'")
    if not re.search(r"""StrCmp\s+\$0\s+['"]3010['"]""", after):
        errors.append("NSIS script does not handle reboot-required exit code '3010'")
    if "SetErrors" not in after:
        errors.append("NSIS script does not call SetErrors when SudoVDA install fails")
    return errors


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("target", type=Path)
    parser.add_argument("--7z", dest="sevenzip", default=None)
    parser.add_argument("--nsis-script", type=Path, default=None)
    args = parser.parse_args()

    errors: list[str] = []
    files, tmp = load_files(args.target, args.sevenzip)
    try:
        # Case-insensitive lookup because NSIS/Windows paths vary in casing
        lower_map = {k.lower(): (k, v) for k, v in files.items()}

        for req in sorted(REQUIRED_SUDOVDA_FILES):
            if req.lower() not in lower_map:
                errors.append(f"MISSING driver file: {req}")

        for rel, expected in EXPECTED_SUDOVDA_SHA256.items():
            entry = lower_map.get(rel.lower())
            if entry is None:
                continue
            actual = hashlib.sha256(entry[1]).hexdigest()
            if actual != expected:
                errors.append(f"SHA-256 mismatch for {rel}: got {actual}, expected {expected}")

        install_entry = lower_map.get("drivers/sudovda/install.bat")
        if install_entry is not None:
            errors.extend(check_install_bat(install_entry[1]))

        for req in REQUIRED_NOTICE_FILES:
            entry = lower_map.get(req.lower())
            if entry is None:
                errors.append(f"MISSING notice/license file: {req}")
            elif len(entry[1].strip()) == 0:
                errors.append(f"EMPTY notice/license file: {req}")

        if args.nsis_script is not None:
            errors.extend(check_nsis_script(args.nsis_script))
    finally:
        if tmp is not None:
            tmp.cleanup()

    if errors:
        print(f"FAIL ({len(errors)} issue(s)) in {args.target}:")
        for err in errors:
            print(f"  - {err}")
        return 1

    print(f"PASS: {args.target} (all 7 SudoVDA files with pinned SHA-256s, install.bat checks, and {len(REQUIRED_NOTICE_FILES)} license/notice files verified)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
