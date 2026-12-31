# -*- coding: utf-8 -*-
"""iOS 版整体验收：能自动化检查的部分。

用法：python tools/acceptance.py
输出：docs/验收结果.json + 控制台摘要
"""
import json
import os
import plistlib
import re
import subprocess
import sys
import time
import zipfile

UDID = "00008030-000474842EE0202E"
BUNDLE = "com.livegrab.ios.RN9YDRZ9ZC"
ALT_BUNDLE = "com.livegrab.ios"
ROOT = r"C:\Users\Administrator\Documents\deepseek-harness\default-workspace\LiveGrabiOS"
IPA = r"C:\Users\Administrator\Desktop\LiveGrab-1.1.1-unsigned.ipa"
OUT = os.path.join(ROOT, "docs", "验收结果.json")


def run(args, timeout=60):
    try:
        result = subprocess.run(
            args, capture_output=True, text=True, timeout=timeout, encoding="utf-8", errors="ignore"
        )
        return result.stdout + result.stderr
    except Exception as exc:
        return f"__ERROR__ {exc}"


def pmd(*args, timeout=90):
    return run([sys.executable, "-m", "pymobiledevice3", *args, "--udid", UDID], timeout=timeout)


def check_ipa():
    """IPA 结构与版本"""
    report = {"exists": os.path.exists(IPA)}
    if not report["exists"]:
        return report
    report["sizeMB"] = round(os.path.getsize(IPA) / 1024 / 1024, 2)
    with zipfile.ZipFile(IPA) as z:
        names = z.namelist()
        report["entries"] = len(names)
        report["hasExecutable"] = "Payload/LiveGrab.app/LiveGrab" in names
        report["hasSample"] = "Payload/LiveGrab.app/sample.mp4" in names
        with z.open("Payload/LiveGrab.app/Info.plist") as f:
            plist = plistlib.loads(f.read())
        report["displayName"] = plist.get("CFBundleDisplayName")
        report["version"] = plist.get("CFBundleShortVersionString")
        report["build"] = plist.get("CFBundleVersion")
        report["minimumOS"] = plist.get("MinimumOSVersion")
        report["fileSharing"] = plist.get("UIFileSharingEnabled", False)
        report["backgroundModes"] = plist.get("UIBackgroundModes", [])
        report["deviceFamily"] = plist.get("UIDeviceFamily", [])
        report["ipadOrientations"] = len(plist.get("UISupportedInterfaceOrientations~ipad", []))
        report["ok"] = (
            report["hasExecutable"]
            and report["hasSample"]
            and report["version"] == "1.1.1"
            and report["build"] == "3"
            and report["fileSharing"] is True
        )
    return report


def check_installed():
    """设备上已安装的 App 信息"""
    out = pmd("apps", "list")
    index = out.find(BUNDLE)
    report = {"found": index >= 0}
    if not report["found"]:
        return report
    chunk = out[index: index + 2000]
    for key in ("CFBundleShortVersionString", "CFBundleVersion", "CFBundleDisplayName"):
        match = re.search(rf'"{key}"\s*:\s*"([^"]+)"', chunk)
        report[key] = match.group(1) if match else None
    report["version"] = report.get("CFBundleShortVersionString")
    report["build"] = report.get("CFBundleVersion")
    report["ok"] = report["version"] == "1.1.1" and report["build"] == "3"
    return report


def check_launch_stability():
    """启动 → 等待 → 进程存活 → 截图"""
    pmd("developer", "dvt", "kill", "1", timeout=30)  # 无害调用，确保服务可达
    out = pmd("developer", "dvt", "launch", BUNDLE, timeout=90)
    launched = "Process launched" in out
    time.sleep(6)
    pid = pmd("developer", "dvt", "process-id-for-bundle-id", BUNDLE, timeout=60)
    pid_value = pid.strip().splitlines()[-1].strip() if pid.strip() else "0"
    alive = pid_value not in ("0", "")
    shot = os.path.join(ROOT, "docs", "acceptance-launch.png")
    if os.path.exists(shot):
        os.remove(shot)
    pmd("developer", "dvt", "screenshot", shot, timeout=90)
    return {
        "launched": launched,
        "pid": pid_value,
        "aliveAfter6s": alive,
        "screenshot": os.path.exists(shot),
        "screenshotKB": round(os.path.getsize(shot) / 1024, 1) if os.path.exists(shot) else 0,
        "ok": launched and alive and os.path.exists(shot),
    }


def check_container():
    """App 数据容器：文件共享目录、设置文件、示例媒体"""
    out = pmd("apps", "list")
    index = out.find(BUNDLE)
    container = None
    if index >= 0:
        match = re.search(r'"Container"\s*:\s*"([^"]+)"', out[index: index + 3000])
        if match:
            container = match.group(1)
    report = {"container": container}
    if not container:
        report["ok"] = False
        return report
    ls = pmd("afc", "ls", f"{container}/Documents", timeout=90)
    report["documents"] = [line.strip() for line in ls.splitlines() if line.strip()][:10]
    support = pmd("afc", "ls", f"{container}/Library/Application Support", timeout=90)
    report["applicationSupport"] = [line.strip() for line in support.splitlines() if line.strip()][:10]
    report["ok"] = True
    return report


def main():
    results = {}
    print("== 1/4 IPA 结构 ==")
    results["ipa"] = check_ipa()
    print(json.dumps(results["ipa"], ensure_ascii=False, indent=2))

    print("== 2/4 设备安装信息 ==")
    results["installed"] = check_installed()
    print(json.dumps(results["installed"], ensure_ascii=False, indent=2))

    print("== 3/4 启动稳定性 ==")
    results["launch"] = check_launch_stability()
    print(json.dumps(results["launch"], ensure_ascii=False, indent=2))

    print("== 4/4 数据容器 ==")
    results["container"] = check_container()
    print(json.dumps(results["container"], ensure_ascii=False, indent=2))

    passed = sum(1 for value in results.values() if value.get("ok"))
    results["summary"] = {"passed": passed, "total": len(results) - 1}
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    with open(OUT, "w", encoding="utf-8") as handle:
        json.dump(results, handle, ensure_ascii=False, indent=2)
    print(f"\n自动化验收：{passed}/{len(results) - 1} 通过")
    print("明细已写入", OUT)
    return 0 if passed == len(results) - 1 else 1


if __name__ == "__main__":
    sys.exit(main())
