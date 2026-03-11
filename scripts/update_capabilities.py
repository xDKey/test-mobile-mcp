#!/usr/bin/env python3
import json
import sys
from pathlib import Path


def main() -> int:
    if len(sys.argv) != 6:
        print(
            "usage: update_capabilities.py <path> <device_name> <udid> <app_package> <app_activity>",
            file=sys.stderr,
        )
        return 2

    path = Path(sys.argv[1])
    device_name = sys.argv[2].strip()
    udid = sys.argv[3].strip()
    app_package = sys.argv[4].strip()
    app_activity = sys.argv[5].strip()

    if not device_name:
        print("device_name must not be empty", file=sys.stderr)
        return 1
    if not udid:
        print("udid must not be empty", file=sys.stderr)
        return 1
    if not app_package:
        print("app_package must not be empty", file=sys.stderr)
        return 1
    if not app_activity:
        print("app_activity must not be empty", file=sys.stderr)
        return 1

    if path.exists():
        data = json.loads(path.read_text())
    else:
        data = {"android": {}, "ios": {}, "general": {}}

    android = data.setdefault("android", {})
    data.setdefault("ios", {})
    data.setdefault("general", {})

    android.update(
        {
            "platformName": "Android",
            "appium:automationName": "UiAutomator2",
            "appium:deviceName": device_name,
            "appium:udid": udid,
            "appium:noReset": True,
            "appium:forceAppLaunch": True,
            "appium:autoGrantPermissions": True,
            "appium:newCommandTimeout": 180,
            "appium:ignoreHiddenApiPolicyError": True,
            "appium:appPackage": app_package,
            "appium:appActivity": app_activity,
        }
    )

    path.write_text(json.dumps(data, ensure_ascii=True, indent=2) + "\n")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
