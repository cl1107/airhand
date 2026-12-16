#!/usr/bin/env python3
"""Generate / update the unofficial Airhand iOS catalog from an official release and local IPA.
Does not install, execute, extract to disk, sign, or publish the app.
"""
import argparse
import hashlib
import json
import plistlib
import re
import struct
from datetime import datetime
from pathlib import Path
from zipfile import ZipFile

APP = "app.airhand.ios"
EXT = APP + ".broadcast"
ORIGIN = "https://github.com/sqlpxc/airhand"
SOURCE = "https://raw.githubusercontent.com/cl1107/airhand/refs/heads/altstore-source/source.json"
ICON = "https://raw.githubusercontent.com/sqlpxc/airhand/5b96bada0501ca107e823cc5407b06b5b8276c0c/ios/Airhand/Assets.xcassets/AppIcon.appiconset/AppIcon.png"
ENTITLEMENTS = {"com.apple.security.application-groups"}
PRIVACY = {"NSLocalNetworkUsageDescription", "NSMicrophoneUsageDescription"}
MAX_IPA = 100 * 1024 * 1024


def need(ok, message):
    if not ok:
        raise ValueError(message)


def tuple_version(value):
    need(re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", value), "unexpected app version")
    return tuple(map(int, value.split(".")))


def read_entitlements(data):
    # Selected upstream IPA contains a thin, little-endian 64-bit iOS Mach-O.
    need(data[:4] == b"\xcf\xfa\xed\xfe", "new executable format; review required")
    commands, length = struct.unpack_from("<II", data, 16)
    end = 32 + length
    need(commands <= 256 and end <= len(data), "invalid Mach-O commands")
    i = 32
    for _ in range(commands):
        need(i + 8 <= end, "invalid load command header")
        command, size = struct.unpack_from("<II", data, i)
        need(size >= 8 and i + size <= end, "invalid load command")
        if command == 0x1D:
            need(size == 16, "invalid code signature command")
            start, size = struct.unpack_from("<II", data, i + 8)
            need(start + size <= len(data) and size >= 12, "invalid signature location")
            signature = data[start:start + size]
            magic, length, count = struct.unpack_from(">III", signature)
            need(magic == 0xfade0cc0 and 12 + 8 * count <= length <= size, "invalid signature format")
            for j in range(count):
                slot, offset = struct.unpack_from(">II", signature, 12 + j * 8)
                if slot != 5:
                    continue
                need(offset + 8 <= length, "invalid entitlements location")
                magic, item_size = struct.unpack_from(">II", signature, offset)
                need(magic == 0xfade7171 and 8 < item_size and offset + item_size <= length,
                     "unsupported entitlements format")
                entries = plistlib.loads(signature[offset + 8:offset + item_size].rstrip(b"\0"))
                need(isinstance(entries, dict), "invalid entitlements plist")
                need(set(entries) == ENTITLEMENTS and entries["com.apple.security.application-groups"] == ["group.app.airhand.ios"],
                     "permission changed; review required")
                return set(entries)
            raise ValueError("expected XML entitlements missing")
        i += size
    raise ValueError("expected Mach-O signature metadata missing")


def package(ipa, asset):
    need(ipa.stat().st_size == asset["size"] <= MAX_IPA, "incorrect IPA length")
    with ipa.open("rb") as f:
        digest = hashlib.file_digest(f, "sha256").hexdigest()
    need(asset["digest"] == "sha256:" + digest, "official SHA-256 mismatch")
    with ZipFile(ipa) as archive:
        infos = archive.infolist()
        names = [i.filename for i in infos]
        need(len(names) == len(set(names)), "duplicate IPA member")
        need(len(infos) <= 10000 and sum(i.file_size for i in infos) <= 350 * 1024 * 1024,
             "IPA expanded size exceeds safe input limit")
        pls = [n for n in names if re.fullmatch(r"Payload/[^/]+\.app/(?:PlugIns/[^/]+\.appex/)?Info\.plist", n)]
        need(len(pls) == 2 and sum("/PlugIns/" in n for n in pls) == 1,
             "app or extension layout changed")
        main = ext = None
        entitlements = set()
        privacy = {}
        for member in pls:
            p = plistlib.loads(archive.read(member))
            executable = p["CFBundleExecutable"]
            need(re.fullmatch(r"[A-Za-z0-9_.-]+", executable) and executable not in {".", ".."},
                 "invalid executable name")
            entitlements |= read_entitlements(archive.read(member.rsplit("/", 1)[0] + "/" + executable))
            is_ext = "/PlugIns/" in member
            need(p["CFBundleIdentifier"] == (EXT if is_ext else APP), "bundle ID changed")
            for key, value in p.items():
                if "UsageDescription" in key:
                    need(isinstance(value, str) and value.strip() and (key not in privacy or privacy[key] == value),
                         "permission metadata changed")
                    privacy[key] = value
            if is_ext:
                ext = p
            else:
                main = p
        need(set(privacy) == PRIVACY, "privacy keys changed; review required")
        for key in ("CFBundleShortVersionString", "CFBundleVersion", "MinimumOSVersion"):
            need(main[key] == ext[key], "main app and extension metadata differ")
        return main, digest, {"entitlements": sorted(entitlements), "privacy": privacy}


def generate(release, ipa, previous):
    version = release["tag_name"].removeprefix("v")
    need(release["tag_name"] == "v" + version and tuple_version(version) and not release["prerelease"] and not release["draft"],
         "not an official stable tag")
    tag_url = ORIGIN + "/releases/tag/v" + version
    need(release["html_url"] == tag_url, "unexpected release origin")
    name = f"Airhand_{version}_ios-unsigned.ipa"
    url = ORIGIN + f"/releases/download/v{version}/{name}"
    matches = [a for a in release["assets"] if a["name"] == name and a["browser_download_url"] == url]
    need(len(matches) == 1, "official IPA not found")
    asset = matches[0]
    plist, digest, permissions = package(ipa, asset)
    need(plist["CFBundleShortVersionString"] == version, "tag and Info.plist version differ")
    build = plist["CFBundleVersion"]
    need(re.fullmatch(r"[0-9]+(?:\.[0-9]+){0,2}", build), "unsupported build version")
    minimum = plist["MinimumOSVersion"]
    need(re.fullmatch(r"[0-9]+(?:\.[0-9]+){1,2}", minimum), "unsupported minimum iOS version")
    datetime.fromisoformat(release["published_at"].replace("Z", "+00:00"))
    entry = {
        "version": version, "buildVersion": build, "date": release["published_at"],
        "localizedDescription": f"Airhand 官方 {version} iOS 发布包。版本说明：{tag_url}",
        "downloadURL": url, "size": asset["size"], "sha256": digest, "minOSVersion": minimum,
    }
    if previous is None:
        previous = {
            "name": "Airhand iOS（Clly 的非官方索引）", "identifier": "io.github.cl1107.airhand.ios",
            "sourceURL": SOURCE, "subtitle": "只索引 Airhand 官方 GitHub Release 的 iOS IPA",
            "description": "独立索引，非 Airhand 官方源。不会重新打包或托管 IPA。仅供 AltStore Classic。",
            "website": ORIGIN, "iconURL": ICON, "tintColor": "#168CF5",
            "apps": [{
                "name": "Airhand", "bundleIdentifier": APP, "developerName": "Airhand (sqlpxc)",
                "subtitle": "跨平台远程桌面", "localizedDescription": "Airhand 的官方 iOS 构建，由 AltStore Classic 签名安装。",
                "iconURL": ICON, "tintColor": "#168CF5", "versions": [], "appPermissions": permissions,
            }], "news": [],
        }
    need(previous.get("sourceURL") == SOURCE and len(previous["apps"]) == 1 and
         previous["apps"][0]["bundleIdentifier"] == APP, "unexpected source identity")
    app = previous["apps"][0]
    need(app["appPermissions"] == permissions, "privacy descriptions or permissions changed; review required")
    if app["versions"]:
        current = app["versions"][0]
        if current["version"] == version:
            need(current["sha256"] == digest and current["buildVersion"] == build,
                 "published version was replaced; review required")
            return previous
        need(tuple_version(version) > tuple_version(current["version"]), "refusing a version rollback")
    app["versions"].insert(0, entry)
    return previous


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("release", type=Path, help="GitHub API official release JSON")
    parser.add_argument("ipa", type=Path, help="original local release IPA")
    parser.add_argument("--previous", type=Path, help="served source.json before the update")
    args = parser.parse_args()
    print(json.dumps(generate(json.loads(args.release.read_text()), args.ipa,
                              json.loads(args.previous.read_text()) if args.previous else None),
                     indent=2, ensure_ascii=False))
