"""Release metadata and appcast generation; Sparkle performs all signing."""
import argparse
import base64
from datetime import datetime, timezone
from email.utils import format_datetime
import json
import os
from pathlib import Path
import plistlib
import re
from urllib.parse import urlparse
import xml.etree.ElementTree as ET

SPARKLE = "http://www.andymatuschak.org/xml-namespaces/sparkle"
ET.register_namespace("sparkle", SPARKLE)


def require(condition, message):
    if not condition:
        raise ValueError(message)


def b64(value, length):
    require(len(base64.b64decode(value, validate=True)) == length, "Invalid key or signature length")


def https_url(value):
    parsed = urlparse(value)
    require(parsed.scheme == "https" and parsed.hostname and not parsed.username
            and not parsed.password and not parsed.fragment, "An HTTPS URL is required")
    return value


def metadata(info):
    version = info["CFBundleShortVersionString"]
    build = info["CFBundleVersion"]
    require(re.fullmatch(r"(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)", version),
            "Version must be three numbers, e.g. 0.4.5")
    require(re.fullmatch(r"[1-9][0-9]*", build), "Build must be a positive integer")
    return {"version": version, "build": build, "tag": f"desktop-v{version}-{build}",
            "archive": f"autoMate-{version}-{build}-mac-arm64.zip"}


def configure(path, env):
    info = plistlib.loads(path.read_bytes())
    for variable, key in [("AUTOMATE_VERSION", "CFBundleShortVersionString"),
                          ("AUTOMATE_BUILD", "CFBundleVersion"),
                          ("AUTOMATE_UPDATE_PUBLIC_KEY", "SUPublicEDKey"),
                          ("AUTOMATE_UPDATE_FEED_URL", "SUFeedURL")]:
        if env.get(variable):
            info[key] = env[variable]
    metadata(info)
    https_url(info["SUFeedURL"])
    if "SUPublicEDKey" in info:
        b64(info["SUPublicEDKey"], 32)
    path.write_bytes(plistlib.dumps(info, sort_keys=False))


def appcast(info, archive, signature, repository, notes):
    data = metadata(info)
    require(archive.name == data["archive"], "Archive name does not match bundle version")
    require(archive.stat().st_size > 0, "Empty archive")
    require(re.fullmatch(r"[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+", repository), "Invalid repository")
    require(info["CFBundleIdentifier"] == "local.tongmu.mini", "Unexpected application")
    b64(info["SUPublicEDKey"], 32)
    b64(signature, 64)
    release = f"https://github.com/{repository}/releases"
    feed = https_url(info["SUFeedURL"])
    root = ET.Element("rss", version="2.0")
    channel = ET.SubElement(root, "channel")
    ET.SubElement(channel, "title").text = "桐木 · 桌面试用版"
    ET.SubElement(channel, "link").text = feed
    ET.SubElement(channel, "description").text = "macOS Apple Silicon 试用版更新"
    ET.SubElement(channel, f"{{{SPARKLE}}}bundleIdentifier").text = info["CFBundleIdentifier"]
    item = ET.SubElement(channel, "item")
    ET.SubElement(item, "title").text = f"桐木 {data['version']} ({data['build']})"
    ET.SubElement(item, "link").text = f"{release}/tag/{data['tag']}"
    ET.SubElement(item, "pubDate").text = format_datetime(datetime.now(timezone.utc))
    for key, value in [("version", data["build"]), ("shortVersionString", data["version"]),
                       ("minimumSystemVersion", info["LSMinimumSystemVersion"]),
                       ("hardwareRequirements", "arm64")]:
        ET.SubElement(item, f"{{{SPARKLE}}}{key}").text = value
    ET.SubElement(item, "description", {f"{{{SPARKLE}}}format": "plain-text"}).text = notes
    ET.SubElement(item, "enclosure", {
        "url": f"{release}/download/{data['tag']}/{data['archive']}",
        "length": str(archive.stat().st_size), "type": "application/octet-stream",
        f"{{{SPARKLE}}}edSignature": signature,
    })
    ET.indent(root)
    return ET.tostring(root, encoding="utf-8", xml_declaration=True) + b"\n"


def download_page(appcast_file, windows_file, repository, signed=False):
    """Link only to the pair of installers in this release, never the legacy server."""
    require(re.fullmatch(r"[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+", repository), "Invalid repository")
    items = ET.parse(appcast_file).findall("channel/item")
    require(len(items) == 1, "Expected one desktop update")
    item = items[0]
    data = metadata({"CFBundleVersion": item.findtext(f"{{{SPARKLE}}}version"),
                     "CFBundleShortVersionString": item.findtext(f"{{{SPARKLE}}}shortVersionString")})
    version, build, tag = data["version"], data["build"], data["tag"]
    windows = json.loads(windows_file.read_text(encoding="utf-8"))
    require((windows["repo"], windows["version"], windows["build"]) == (repository, version, int(build)),
            "Windows and Mac releases must match")
    base = f"https://github.com/{repository}/releases"
    download = f"{base}/download/{tag}"
    mac = f"{download}/{data['archive']}"
    require(item.find("enclosure").get("url") == mac, "Wrong Mac download URL")
    minimum = item.findtext(f"{{{SPARKLE}}}minimumSystemVersion")
    require(re.fullmatch(r"[0-9]+(?:\.[0-9]+){0,2}", minimum), "Invalid minimum macOS version")
    require(item.findtext(f"{{{SPARKLE}}}hardwareRequirements") == "arm64", "Unexpected architecture")
    win = f"{download}/Tongmu-{version}-{build}-win-x64.exe"
    warning = "" if signed else "这版 Mac 应用尚未公证，Windows 安装包暂无发布者证书。首次安装时，系统可能提示无法确认开发者。\n\n"
    return f"""# 桐木 · 桌面试用版 {version}

把测试记录拖进来，看看还缺哪些证据。把会议纪要贴进来，找出谁要在什么时间做什么。无需注册，材料在本机处理。

| 选择设备 | 首次安装 |
| --- | --- |
| [下载 Mac 版]({mac}) | Apple 芯片，macOS {minimum} 或更高版本。解压后把「桐木」拖到「应用程序」。 |
| [下载 Windows 版]({win}) | Windows x64。双击下载的安装包。 |

{warning}第一次打开，切换示例的「原稿」和「修改稿」就能看到核对效果。也可以直接拖入 Word、PDF 或截图。

已安装桐木的设备看到「有更新」后，点开确认即可升级。

[第 {build} 版更新说明]({base}/tag/{tag}) · [文件校验值]({download}/SHA256SUMS)
"""


def check_newer(current, previous):
    def versions(path):
        channel = ET.parse(path).find("channel")
        require(channel is not None, "Missing appcast channel")
        require(channel.findtext(f"{{{SPARKLE}}}bundleIdentifier") == "local.tongmu.mini",
                "Wrong application in feed")
        items = channel.findall("item")
        require(items, "Empty update feed")
        return [metadata({"CFBundleVersion": item.findtext(f"{{{SPARKLE}}}version"),
                          "CFBundleShortVersionString": item.findtext(f"{{{SPARKLE}}}shortVersionString")})
                for item in items]
    new = versions(current)
    old = versions(previous)
    require(len(new) == 1, "Expected one new full update")
    require(int(new[0]["build"]) > max(int(item["build"]) for item in old),
            "Build must be newer than the published build; never reuse a release")
    require(tuple(map(int, new[0]["version"].split('.'))) >=
            max(tuple(map(int, item["version"].split('.'))) for item in old),
            "Version is older than the published version")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    for name in ["configure", "metadata"]:
        commands.add_parser(name).add_argument("plist", type=Path)
    feed = commands.add_parser("appcast")
    for name in ["plist", "archive", "notes", "output"]:
        feed.add_argument(f"--{name}", type=Path, required=True)
    feed.add_argument("--signature", required=True)
    feed.add_argument("--repository", required=True)
    page = commands.add_parser("downloads")
    page.add_argument("appcast", type=Path)
    page.add_argument("windows", type=Path)
    page.add_argument("repository")
    newer = commands.add_parser("newer")
    newer.add_argument("current", type=Path)
    newer.add_argument("previous", type=Path)
    args = parser.parse_args()
    if args.command == "configure":
        configure(args.plist, os.environ)
    elif args.command == "metadata":
        print(json.dumps(metadata(plistlib.loads(args.plist.read_bytes()))))
    elif args.command == "downloads":
        print(download_page(args.appcast, args.windows, args.repository,
                            os.getenv("DESKTOP_SIGNING") == "required"), end="")
    elif args.command == "newer":
        check_newer(args.current, args.previous)
    else:
        args.output.write_bytes(appcast(plistlib.loads(args.plist.read_bytes()), args.archive,
                                      args.signature, args.repository, args.notes.read_text()))


if __name__ == "__main__":
    main()
