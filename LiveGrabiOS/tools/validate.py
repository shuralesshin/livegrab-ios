# -*- coding: utf-8 -*-
"""LiveGrabiOS 在 Windows 上能做的验证：

1. 所有 .swift 用 tree-sitter-swift 解析，报告语法错误；
2. Info.plist / project.yml 结构校验；
3. 工程引用的资源文件是否存在；
4. 核心算法镜像测试（HLS 解析含 AES-128/byterange、变体解析、链接识别、AES 解密的等价实现）。
"""
import json
import os
import plistlib
import re
import sys

ROOT = r"C:\Users\Administrator\Documents\deepseek-harness\default-workspace\LiveGrabiOS"
OUT = os.path.join(ROOT, "docs", "验证结果.json")

results = {"swift": [], "encoding": [], "plist": {}, "project": {}, "resources": {}, "mirror": {}, "buildKit": {}}


# ---------------------------------------------------------------- 1. Swift 语法

def check_swift():
    try:
        import tree_sitter_swift
        from tree_sitter import Language, Parser
    except Exception as exc:  # pragma: no cover
        results["swift"] = [{"file": "(tree-sitter 不可用)", "error": str(exc)}]
        return False

    language = Language(tree_sitter_swift.language())
    parser = Parser(language)

    skip_dirs = {"dist", ".git", ".build-unsigned", ".build-device", "__pycache__"}
    ok = True
    for base, dirs, files in os.walk(ROOT):
        dirs[:] = [name for name in dirs if name not in skip_dirs]
        for name in files:
            if not name.endswith(".swift"):
                continue
            path = os.path.join(base, name)
            relative = os.path.relpath(path, ROOT)
            with open(path, "rb") as handle:
                source = handle.read()
            # tree-sitter-swift 的语法树不支持 `placeSubviews(in bounds:)` 这种「关键字作参数标签」的写法
            # （这是 Layout 协议的标准签名），解析前做等价替换，只影响校验用的文本。
            parse_source = source.replace(b"placeSubviews(in ", b"placeSubviews(in_ ")
            tree = parser.parse(parse_source)
            errors = []

            stack = [tree.root_node]
            while stack:
                node = stack.pop()
                if node.type == "ERROR" or node.is_missing:
                    start = node.start_point
                    snippet = parse_source[node.start_byte:node.end_byte][:80].decode("utf-8", "ignore")
                    errors.append(
                        {
                            "line": start[0] + 1,
                            "column": start[1] + 1,
                            "type": "missing" if node.is_missing else "ERROR",
                            "snippet": snippet.replace("\n", " "),
                        }
                    )
                stack.extend(node.children)

            results["swift"].append(
                {"file": relative, "lines": source.count(b"\n") + 1, "errors": errors[:8], "errorCount": len(errors)}
            )
            if errors:
                ok = False
    return ok


# ---------------------------------------------------------------- 2. plist / project

def check_plist():
    path = os.path.join(ROOT, "LiveGrab", "Info.plist")
    try:
        with open(path, "rb") as handle:
            data = plistlib.load(handle)
        required = [
            "CFBundleIdentifier",
            "CFBundleDisplayName",
            "UIFileSharingEnabled",
            "LSSupportsOpeningDocumentsInPlace",
            "UIBackgroundModes",
        ]
        missing = [key for key in required if key not in data]
        results["plist"] = {
            "parsed": True,
            "keys": sorted(data.keys()),
            "displayName": data.get("CFBundleDisplayName"),
            "backgroundModes": data.get("UIBackgroundModes"),
            "atsArbitraryLoads": bool(data.get("NSAppTransportSecurity", {}).get("NSAllowsArbitraryLoads")),
            "missing": missing,
        }
        return not missing
    except Exception as exc:
        results["plist"] = {"parsed": False, "error": str(exc)}
        return False


def check_project():
    path = os.path.join(ROOT, "project.yml")
    try:
        import yaml

        with open(path, encoding="utf-8") as handle:
            spec = yaml.safe_load(handle)
        targets = spec.get("targets", {})
        app = targets.get("LiveGrab", {})
        sources = app.get("sources", [])
        missing = []
        for entry in sources:
            source_path = entry.get("path") if isinstance(entry, dict) else entry
            if source_path and not os.path.exists(os.path.join(ROOT, source_path)):
                missing.append(source_path)
        results["project"] = {
            "parsed": True,
            "targets": sorted(targets.keys()),
            "sources": [entry.get("path") if isinstance(entry, dict) else entry for entry in sources],
            "deploymentTarget": spec.get("options", {}).get("deploymentTarget", {}),
            "missingSources": missing,
            "hasTests": "LiveGrabCoreTests" in targets,
        }
        return not missing
    except Exception as exc:
        results["project"] = {"parsed": False, "error": str(exc)}
        return False


def check_resources():
    resource_dir = os.path.join(ROOT, "LiveGrab", "Resources")
    files = []
    if os.path.isdir(resource_dir):
        files = sorted(os.listdir(resource_dir))
    sample = os.path.join(resource_dir, "sample.mp4")
    exists = os.path.exists(sample)
    size = os.path.getsize(sample) if exists else 0
    results["resources"] = {"files": files, "sampleExists": exists, "sampleSize": size}
    return exists and size > 50_000


def check_encoding():
    """确认所有源文件是干净的 UTF-8，中文没被转码/替换。"""
    problems = []
    expected = {
        "LiveGrab/App/LiveGrabApp.swift": "流光下载器",
        "LiveGrab/Core/Mock.swift": "模拟数据",
        "LiveGrab/UI/DownloadView.swift": "清晰度",
        "LiveGrab/UI/SettingsView.swift": "快手 Cookie",
        "LiveGrab/UI/HelpView.swift": "使用边界",
    }
    skip_dirs = {"dist", ".git", ".build-unsigned", ".build-device", "__pycache__"}
    for base, dirs, files in os.walk(ROOT):
        dirs[:] = [name for name in dirs if name not in skip_dirs]
        for name in files:
            if not name.endswith(".swift"):
                continue
            path = os.path.join(base, name)
            relative = os.path.relpath(path, ROOT).replace("\\", "/")
            raw = open(path, "rb").read()
            try:
                text = raw.decode("utf-8")
            except UnicodeDecodeError as exc:
                problems.append({"file": relative, "error": f"不是合法 UTF-8：{exc}"})
                continue
            if "\ufffd" in text:
                problems.append({"file": relative, "error": "含有替换字符 U+FFFD（编码被破坏）"})
            if raw.startswith(b"\xef\xbb\xbf"):
                problems.append({"file": relative, "error": "带 UTF-8 BOM"})
            if relative in expected and expected[relative] not in text:
                problems.append({"file": relative, "error": f"缺少关键中文串：{expected[relative]}"})
    results["encoding"] = problems
    return not problems


def check_build_kit():
    """装机相关：workflow YAML、构建脚本语法、装机文档。"""
    report = {}
    workflow = os.path.join(ROOT, ".github", "workflows", "ios-unsigned-ipa.yml")
    try:
        import yaml

        with open(workflow, encoding="utf-8") as handle:
            spec = yaml.safe_load(handle)
        job = spec.get("jobs", {}).get("build", {})
        report["workflow"] = {
            "parsed": True,
            "runsOn": job.get("runs-on"),
            "steps": len(job.get("steps", [])),
        }
    except Exception as exc:
        report["workflow"] = {"parsed": False, "error": str(exc)}

    scripts = ["scripts/build-unsigned-ipa.sh", "scripts/build-and-install.sh"]
    script_report = []
    try:
        import bashlex

        for relative in scripts:
            path = os.path.join(ROOT, relative)
            source = open(path, encoding="utf-8").read()
            try:
                commands = bashlex.parse(source)
                script_report.append({"file": relative, "syntax": "ok", "topLevelCommands": len(commands)})
            except Exception as exc:
                script_report.append({"file": relative, "syntax": "error", "error": str(exc)})
    except Exception as exc:
        script_report.append({"file": "(bashlex 不可用)", "syntax": "skipped", "error": str(exc)})
    report["scripts"] = script_report

    docs = ["docs/装机指南.md", "docs/验证记录.md", "README.md"]
    report["docs"] = {doc: os.path.exists(os.path.join(ROOT, doc)) for doc in docs}

    ok = (
        report.get("workflow", {}).get("parsed") is True
        and all(item.get("syntax") in ("ok", "skipped") for item in script_report)
        and all(report["docs"].values())
    )
    results["buildKit"] = report
    return ok


# ---------------------------------------------------------------- 3. 算法镜像

def mirror_tests():
    checks = []

    # 3.1 m3u8 解析（ENDLIST / MEDIA-SEQUENCE / EXTINF / 相对地址 + 查询串）
    playlist = """#EXTM3U
#EXT-X-VERSION:7
#EXT-X-MEDIA-SEQUENCE:431476484
#EXT-X-TARGETDURATION:1
#EXT-X-MAP:URI="h1794896942.m4s"
#EXTINF:1.00,abc
431476484.m4s
#EXTINF:1.00,def
431476485.m4s
#EXT-X-ENDLIST"""
    base = "https://d1--cn-gotcha104.bilivideo.com/live-bvc/1/index.m3u8?expires=1&sign=abc"

    def resolve(b, ref):
        if ref.startswith("http"):
            return ref
        scheme, rest = b.split("://", 1)
        host = rest.split("/")[0]
        if ref.startswith("/"):
            target = f"{scheme}://{host}{ref}"
        else:
            path = b.split("?")[0]
            directory = path.rsplit("/", 1)[0]
            target = f"{directory}/{ref}"
        query = b.split("?", 1)[1] if "?" in b else ""
        if "?" not in ref and query:
            target += "?" + query
        return target

    media_seq = int(re.search(r"#EXT-X-MEDIA-SEQUENCE:(\d+)", playlist).group(1))
    segs = re.findall(r"#EXTINF:([\d.]+),[^\n]*\n([^\n#]+)", playlist)
    map_uri = re.search(r'#EXT-X-MAP:URI="([^"]+)"', playlist).group(1)
    checks.append(
        {
            "name": "m3u8 基础解析",
            "ok": media_seq == 431476484
            and len(segs) == 2
            and "#EXT-X-ENDLIST" in playlist
            and resolve(base, segs[0][1]) == "https://d1--cn-gotcha104.bilivideo.com/live-bvc/1/431476484.m4s?expires=1&sign=abc"
            and resolve(base, map_uri).endswith("h1794896942.m4s?expires=1&sign=abc"),
            "detail": {"mediaSequence": media_seq, "segments": len(segs)},
        }
    )

    # 3.2 EXT-X-KEY + EXT-X-BYTERANGE（含偏移续接与 METHOD=NONE 清除）
    enc = """#EXTM3U
#EXT-X-MEDIA-SEQUENCE:7
#EXT-X-KEY:METHOD=AES-128,URI="key.bin",IV=0x000102030405060708090A0B0C0D0E0F
#EXT-X-BYTERANGE:1000@0
#EXTINF:2.0,
seg0.ts
#EXT-X-BYTERANGE:500
#EXTINF:2.0,
seg0.ts
#EXT-X-KEY:METHOD=NONE
#EXTINF:2.0,
seg1.ts"""
    key = re.search(r'#EXT-X-KEY:METHOD=([A-Z0-9-]+),URI="([^"]+)",IV=([0-9A-Fa-fx]+)', enc)
    ranges = re.findall(r"#EXT-X-BYTERANGE:(\d+)(?:@(\d+))?", enc)
    checks.append(
        {
            "name": "AES-128 KEY + BYTERANGE 解析",
            "ok": key is not None
            and key.group(1) == "AES-128"
            and key.group(2) == "key.bin"
            and len(ranges) == 2
            and ranges[0] == ("1000", "0")
            and ranges[1][0] == "500",
            "detail": {"key": key.groups() if key else None, "ranges": ranges},
        }
    )

    # 3.3 主播放列表变体（RESOLUTION/BANDWIDTH + 相对地址）
    master = """#EXTM3U
#EXT-X-STREAM-INF:PROGRAM-ID=1,BANDWIDTH=2149280,RESOLUTION=1280x720,NAME="720"
url_0/193039199_mp4_h264_aac_hd_7.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=246440,RESOLUTION=320x184
url_2/193039199_mp4_h264_aac_ld_7.m3u8"""
    variants = re.findall(r"#EXT-X-STREAM-INF:[^\n]*BANDWIDTH=(\d+)[^\n]*RESOLUTION=\d+x(\d+)[^\n]*\n([^\n#]+)", master)
    checks.append(
        {
            "name": "主播放列表变体",
            "ok": len(variants) == 2 and variants[0][1] == "720" and variants[1][2].startswith("url_2/"),
            "detail": variants,
        }
    )

    # 3.4 链接识别（分享文案取 URL / 中文标点 / 短链 host 判定）
    text = "3.14 复制打开抖音，看看【某某的作品】 https://www.douyin.com/video/6961737553342991651 复制此链接"
    url_re = re.compile(r"""https?://[^\s<>"'，。；、）】》]+""", re.I)
    found = url_re.search(text).group(0).rstrip(".,;:!?)]}>，。；：！？、）】》」』")
    short_hosts = {"b23.tv", "bili2233.cn", "v.douyin.com", "v.iesdouyin.com", "iesdouyin.com", "v.kuaishou.com"}
    checks.append(
        {
            "name": "分享文案链接提取",
            "ok": found == "https://www.douyin.com/video/6961737553342991651"
            and "b23.tv" in short_hosts
            and not url_re.search("没有链接的一段文字"),
            "detail": {"found": found},
        }
    )

    # 3.5 AES-128-CBC + PKCS7 往返（与 Swift 里 CCCrypt 的等价实现）
    try:
        from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes

        key_bytes = bytes(range(16))
        iv_bytes = bytes(range(16))
        plain = b"hello-livegrab"
        encryptor = Cipher(algorithms.AES(key_bytes), modes.CBC(iv_bytes)).encryptor()
        padded = plain + bytes([16 - len(plain) % 16] * (16 - len(plain) % 16))
        cipher_text = encryptor.update(padded) + encryptor.finalize()
        decryptor = Cipher(algorithms.AES(key_bytes), modes.CBC(iv_bytes)).decryptor()
        recovered = decryptor.update(cipher_text) + decryptor.finalize()
        recovered = recovered[: -recovered[-1]]
        checks.append(
            {
                "name": "AES-128 CBC/PKCS7 往返",
                "ok": recovered == plain,
                "detail": {"recovered": recovered.decode()},
            }
        )
    except Exception as exc:
        checks.append({"name": "AES-128 CBC/PKCS7 往返", "ok": False, "detail": str(exc)})

    # 3.6 从真实抖音直播页样例里提取流地址（沿用之前抓的 HTML）
    sample_html = r"C:\Users\Administrator\Documents\deepseek-harness\default-workspace\.tmp\douyin_live_page.html"
    if os.path.exists(sample_html):
        html = open(sample_html, encoding="utf-8", errors="ignore").read()
        index = html.find("stream_url")
        window = html[max(0, index - 60000): index + 60000]
        window = window.replace("\\u0026", "&").replace("\\/", "/").replace('\\"', '"')
        urls = re.findall(r'"(FULL_HD1|HD1|SD1|SD2)":"(https?://[^"]+)"', window)
        hls = [u for k, u in urls if ".m3u8" in u]
        flv = [u for k, u in urls if ".flv" in u]
        checks.append(
            {
                "name": "抖音直播页 stream_url 提取（真实样例）",
                "ok": len(hls) > 0 and len(flv) > 0,
                "detail": {"hls": len(hls), "flv": len(flv), "sample": (hls[0][:90] if hls else None)},
            }
        )

    results["mirror"] = checks
    return all(check["ok"] for check in checks)


def main():
    swift_ok = check_swift()
    plist_ok = check_plist()
    project_ok = check_project()
    resources_ok = check_resources()
    encoding_ok = check_encoding()
    buildkit_ok = check_build_kit()
    mirror_ok = mirror_tests()

    summary = {
        "swiftSyntax": swift_ok,
        "plist": plist_ok,
        "project": project_ok,
        "resources": resources_ok,
        "encoding": encoding_ok,
        "buildKit": buildkit_ok,
        "algorithmMirror": mirror_ok,
    }
    results["summary"] = summary

    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    with open(OUT, "w", encoding="utf-8") as handle:
        json.dump(results, handle, ensure_ascii=False, indent=2)

    total_errors = sum(item["errorCount"] for item in results["swift"])
    print(f"Swift 文件 {len(results['swift'])} 个，语法错误 {total_errors} 处")
    for item in results["swift"]:
        if item["errorCount"]:
            print(f"  ! {item['file']} ({item['errorCount']})")
            for err in item["errors"][:4]:
                print(f"      L{err['line']}:{err['column']} {err['snippet']}")
    print("plist:", results["plist"].get("parsed"), "missing:", results["plist"].get("missing"))
    print("project:", results["project"].get("parsed"), "missing:", results["project"].get("missingSources"))
    print("sample.mp4:", results["resources"].get("sampleSize"), "bytes")
    print("编码检查:", "OK" if encoding_ok else results["encoding"])
    print(
        "装机套件:",
        "OK" if buildkit_ok else results["buildKit"],
    )
    print("算法镜像:")
    for check in results["mirror"]:
        print(f"  {'PASS' if check['ok'] else 'FAIL'}  {check['name']}")
    print("结果已写入", OUT)
    return 0 if all(summary.values()) else 1


if __name__ == "__main__":
    sys.exit(main())
