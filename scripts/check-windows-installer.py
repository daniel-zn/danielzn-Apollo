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
import struct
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
    "licenses/ffmpeg-COPYING.GPLv2.txt",
    "licenses/ffmpeg-COPYING.LGPLv2.1.txt",
    "licenses/ffmpeg-LICENSE.md",
    "licenses/SVT-AV1-LICENSE.md",
    "licenses/SVT-AV1-PATENTS.md",
    "licenses/x264-COPYING.txt",
    "licenses/x265-COPYING.txt",
    "licenses/json11-LICENSE.txt",
    "licenses/AMF-LICENSE.txt",
    "licenses/libidn2-COPYING.txt",
    "licenses/libidn2-COPYING.LESSERv3.txt",
    "licenses/libidn2-COPYINGv2.txt",
    "licenses/libidn2-COPYING.unicode.txt",
    "licenses/nvapi-open-source-sdk-LICENSE.txt",
    "licenses/nv-codec-headers-LICENSE.txt",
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


def pe_authenticode_digest(data: bytes, alg: str) -> bytes:
    """Compute the PE Authenticode digest (Microsoft PE/COFF spec) without a trust store."""
    if data[:2] != b"MZ":
        raise ValueError("not a PE file (missing MZ header)")
    pe_off = struct.unpack_from("<I", data, 0x3C)[0]
    if data[pe_off:pe_off + 4] != b"PE\0\0":
        raise ValueError("not a PE file (missing PE signature)")
    coff_off = pe_off + 4
    num_sections = struct.unpack_from("<H", data, coff_off + 2)[0]
    opt_size = struct.unpack_from("<H", data, coff_off + 16)[0]
    opt_off = coff_off + 20
    magic = struct.unpack_from("<H", data, opt_off)[0]
    if magic == 0x10B:  # PE32
        cert_dir_off = opt_off + 128
        num_rva_off = opt_off + 92
    elif magic == 0x20B:  # PE32+
        cert_dir_off = opt_off + 144
        num_rva_off = opt_off + 108
    else:
        raise ValueError(f"unsupported PE optional header magic: {magic:#x}")

    checksum_off = opt_off + 64
    size_of_headers = struct.unpack_from("<I", data, opt_off + 60)[0]
    num_rva = struct.unpack_from("<I", data, num_rva_off)[0]
    cert_table_off = 0
    cert_table_size = 0
    if num_rva > 4:
        cert_table_off, cert_table_size = struct.unpack_from("<II", data, cert_dir_off)

    h = hashlib.new(alg)
    h.update(data[:checksum_off])
    if num_rva > 4:
        h.update(data[checksum_off + 4:cert_dir_off])
        h.update(data[cert_dir_off + 8:size_of_headers])
    else:
        h.update(data[checksum_off + 4:size_of_headers])

    sec_off = opt_off + opt_size
    sections = []
    for i in range(num_sections):
        raw_size, raw_ptr = struct.unpack_from("<II", data, sec_off + i * 40 + 16)
        if raw_size > 0:
            sections.append((raw_ptr, raw_size))
    sections.sort(key=lambda s: s[0])

    hashed = size_of_headers
    for raw_ptr, raw_size in sections:
        h.update(data[raw_ptr:raw_ptr + raw_size])
        hashed += raw_size

    end = len(data) - cert_table_size if cert_table_off else len(data)
    if hashed < end:
        h.update(data[hashed:end])
    return h.digest()


def check_catalog_membership(dll_bytes: bytes, inf_bytes: bytes, cat_bytes: bytes) -> list[str]:
    """Verify SudoVDA.dll and SudoVDA.inf digests are embedded as DER OCTET STRINGs in sudovda.cat."""
    errors = []
    try:
        for alg in ("sha1", "sha256"):
            digest = pe_authenticode_digest(dll_bytes, alg)
            der_octet = bytes([0x04, len(digest)]) + digest
            if der_octet not in cat_bytes:
                errors.append(
                    f"SudoVDA.dll Authenticode {alg.upper()} ({digest.hex().upper()}) not found in sudovda.cat"
                )
    except ValueError as exc:
        errors.append(f"SudoVDA.dll PE Authenticode parse failed: {exc}")

    for alg in ("sha1", "sha256"):
        digest = hashlib.new(alg, inf_bytes).digest()
        der_octet = bytes([0x04, len(digest)]) + digest
        if der_octet not in cat_bytes:
            errors.append(
                f"SudoVDA.inf {alg.upper()} ({digest.hex().upper()}) not found in sudovda.cat"
            )
    return errors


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


def check_provenance_notices(content: bytes) -> list[str]:
    """Verify THIRD_PARTY_NOTICES.txt pins the exact build-deps recipe and codec SHAs."""
    text = content.decode("utf-8", errors="replace")
    errors = []
    required_refs = [
        ("build-deps master recipe", "c0a89a80c399dcdd25fa7357d5799c0c7988d547"),
        ("build-deps dist", "a9a7f86328963837e30e21c8901faba00fe81542"),
        ("x264 submodule", "b35605ace3ddf7c1a5d67a2eb553f034aef41d55"),
        ("x265_git submodule", "1d117bed4747758b51bd2c124d738527e30392cb"),
        ("FFmpeg submodule", "6400860b9d4bec5ace91ec3a5e43ad76f9660579"),
        ("SVT-AV1 submodule", "efc905a7c2ed155b3654d7968173622734eeb0c0"),
        ("AMF submodule", "16f7d73e0b45c473e903e46981ed0b91efc4c091"),
        ("nv-codec-headers submodule", "22441b505d9d9afc1e3002290820909846c24bdc"),
        ("x265 json11 patch", "patches/FFmpeg/x265_git/02-uint8_t-undefined.patch"),
    ]
    for label, ref in required_refs:
        if ref not in text:
            errors.append(f"THIRD_PARTY_NOTICES.txt missing pinned {label}: {ref}")
    for wrong_ref in ("0480cb05", "b81f650e"):
        if wrong_ref in text:
            errors.append(f"THIRD_PARTY_NOTICES.txt still cites superseded wrong SHA: {wrong_ref}")
    return errors


def check_install_bat(content: bytes) -> list[str]:
    text = content.decode("utf-8", errors="replace")
    errors = []
    required_files = ("sudovda.cer", "sudovda.cat", "SudoVDA.inf", "SudoVDA.dll", "nefconc.exe")
    m_for = re.search(
        r'for\s+%%F\s+in\s*\(([^)]+)\)\s+do\s*\(\s*if\s+not\s+exist\s+"%%F"',
        text,
        re.IGNORECASE | re.DOTALL,
    )
    if m_for:
        listed = {tok.lower() for tok in m_for.group(1).split()}
        missing_guard = [req for req in required_files if req.lower() not in listed]
        if missing_guard:
            errors.append(f"install.bat existence guard omits: {', '.join(missing_guard)}")
    else:
        for req in required_files:
            if not re.search(rf'if\s+not\s+exist\s+"?{re.escape(req)}"?', text, re.IGNORECASE):
                errors.append(f"install.bat does not guard existence of {req}")
    if "where certutil" in text.lower():
        errors.append("install.bat uses PATH-searchable 'where certutil' instead of System32 path")
    if "%SystemRoot%\\System32\\certutil.exe" not in text:
        errors.append("install.bat does not use %SystemRoot%\\System32\\certutil.exe")
    if "%~dp0nefconc.exe" not in text:
        errors.append("install.bat does not invoke nefconc.exe via %~dp0")
    if "%~dp0SudoVDA.inf" not in text:
        errors.append("install.bat does not pass %~dp0SudoVDA.inf")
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


def check_migrate_config_bat(content: bytes) -> list[str]:
    text = content.decode("utf-8", errors="replace")
    errors = []
    for raw in text.splitlines():
        line = raw.strip()
        if not line or re.match(r"^(rem\b|::)", line, re.IGNORECASE):
            continue
        if re.search(r"\b(?:del|erase)\b.*[*?]", line, re.IGNORECASE):
            errors.append(f"migrate-config.bat uses wildcard deletion that can remove notices/user files: {line}")
    return errors


def check_uninstall_bat(content: bytes) -> list[str]:
    text = content.decode("utf-8", errors="replace")
    errors = []
    for raw in text.splitlines():
        line = raw.strip()
        if not line or re.match(r"^(rem\b|::)", line, re.IGNORECASE):
            continue
        if re.match(r"^pause(?:\s|$)", line, re.IGNORECASE):
            errors.append("uninstall.bat contains interactive 'pause' which hangs nsExec/non-interactive runs")
    if "%~dp0nefconc.exe" not in text:
        errors.append("uninstall.bat does not invoke nefconc.exe via %~dp0")
    if not re.search(r"exit\s+/b\s+%(EXIT_CODE|ERRORLEVEL)%", text, re.IGNORECASE):
        errors.append("uninstall.bat does not propagate exit code with exit /b")
    return errors


def check_nsis_script(path: Path) -> list[str]:
    text = path.read_text(encoding="utf-8", errors="replace")
    errors = []
    m = re.search(r"nsExec::ExecToLog\s+'[^\']*drivers\\+sudovda\\+install\.bat[^\']*'(.*)", text, re.DOTALL)
    if not m:
        return [f"NSIS script does not invoke drivers\\sudovda\\install.bat: {path}"]
    after = m.group(1)
    # Limit inspection to the block before subsequent install commands
    svc_match = re.search(r"migrate-config\.bat|install-service\.bat", after)
    block = after[:svc_match.start()] if svc_match else after[:1200]
    if "Pop $0" not in block:
        errors.append("NSIS script ignores install.bat return value (missing Pop $0)")
    if not re.search(r"""StrCmp\s+\$0\s+['"]0['"]""", block):
        errors.append("NSIS script does not check install.bat exit code against '0'")
    if not re.search(r"""StrCmp\s+\$0\s+['"]3010['"]""", block):
        errors.append("NSIS script does not handle reboot-required exit code '3010'")
    if "SetErrorLevel" not in block:
        errors.append("NSIS script does not call SetErrorLevel on SudoVDA failure (SetErrors alone leaves exit code 0)")
    if not re.search(r"SetErrorLevel\s+3010\b", block):
        errors.append("NSIS script does not emit SetErrorLevel 3010 for silent reboot-required exit")
    if not re.search(r"\bAbort\b", block):
        errors.append("NSIS script does not Abort before downstream steps on fatal SudoVDA failure")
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

        dll_entry = lower_map.get("drivers/sudovda/sudovda.dll")
        inf_entry = lower_map.get("drivers/sudovda/sudovda.inf")
        cat_entry = lower_map.get("drivers/sudovda/sudovda.cat")
        if dll_entry and inf_entry and cat_entry:
            errors.extend(check_catalog_membership(dll_entry[1], inf_entry[1], cat_entry[1]))

        install_entry = lower_map.get("drivers/sudovda/install.bat")
        if install_entry is not None:
            errors.extend(check_install_bat(install_entry[1]))

        uninstall_entry = lower_map.get("drivers/sudovda/uninstall.bat")
        if uninstall_entry is not None:
            errors.extend(check_uninstall_bat(uninstall_entry[1]))

        migrate_entry = lower_map.get("scripts/migrate-config.bat")
        if migrate_entry is not None:
            errors.extend(check_migrate_config_bat(migrate_entry[1]))

        for req in REQUIRED_NOTICE_FILES:
            entry = lower_map.get(req.lower())
            if entry is None:
                errors.append(f"MISSING notice/license file: {req}")
            elif len(entry[1].strip()) == 0:
                errors.append(f"EMPTY notice/license file: {req}")

        notices_entry = lower_map.get("third_party_notices.txt")
        if notices_entry is not None:
            errors.extend(check_provenance_notices(notices_entry[1]))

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

    print(
        f"PASS: {args.target} (all 7 SudoVDA files with pinned SHA-256s, catalog digest membership, "
        f"install.bat checks, and {len(REQUIRED_NOTICE_FILES)} license/notice files verified)"
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
