"""Check real Android app-to-app handoff. This does not assert game/server compatibility.

The emulator is disposable. No credentials are supplied and no ReSA account is created.
Screenshots and UI dumps are kept so a reviewer can see what the client actually did.
"""
from pathlib import Path
import json
import re
import subprocess
import time
import xml.etree.ElementTree as ET

out = Path('smoke-output')
out.mkdir(exist_ok=True)


def adb(*args, timeout=90):
    result = subprocess.run(['adb', *args], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=timeout)
    text = result.stdout.decode('utf-8', errors='replace')
    if result.returncode:
        raise RuntimeError(text[-2000:])
    return text


def capture(name):
    image = subprocess.run(['adb', 'exec-out', 'screencap', '-p'], stdout=subprocess.PIPE, check=True, timeout=30)
    (out / (name + '.png')).write_bytes(image.stdout)
    try:
        adb('shell', 'uiautomator', 'dump', '/sdcard/window.xml', timeout=35)
        adb('pull', '/sdcard/window.xml', str(out / (name + '.xml')))
        return ET.parse(out / (name + '.xml')).getroot()
    except (RuntimeError, subprocess.TimeoutExpired, ET.ParseError):
        return None


try:
    adb('wait-for-device')
    adb('install', '-r', 'android/app/build/outputs/apk/debug/app-debug.apk')
    adb('install', '-r', 'resa.apk', timeout=180)
    adb('logcat', '-c')
    adb('shell', 'am', 'start', '-W', '-n', 'com.barvikha.revival/.MainActivity')
    time.sleep(3)
    root = capture('01-launcher')
    button = None
    for attempt in range(5):
        if root is not None:
            for node in root.iter('node'):
                if node.get('text', '').startswith('Открыть сервер в ReSA'):
                    values = list(map(int, re.findall(r'\d+', node.get('bounds', ''))))
                    if len(values) == 4 and values[2] > values[0] and values[3] > values[1]:
                        button = values
                        break
        if button:
            break
        # Scroll within the measured display, then inspect the UI again.
        size = adb('shell', 'wm', 'size')
        width, height = map(int, re.findall(r'(\d+)x(\d+)', size)[-1])
        adb('shell', 'input', 'swipe', str(width // 2), str(height * 4 // 5), str(width // 2), str(height // 4), '350')
        time.sleep(1)
        root = capture(f'02-launcher-scroll-{attempt}')
    if button is None:
        raise RuntimeError('ReSA button was not found in the actual launcher UI')
    x1, y1, x2, y2 = button
    adb('shell', 'input', 'tap', str((x1 + x2) // 2), str((y1 + y2) // 2))
    time.sleep(15)
    capture('03-resa-after-handoff')
    activities = adb('shell', 'dumpsys', 'activity', 'activities')
    (out / 'activities.txt').write_text(activities, encoding='utf-8')
    resumed = [line for line in activities.splitlines() if 'ResumedActivity' in line or 'mResumedActivity' in line]
    handed_off = any('com.alyn.resamp' in line for line in resumed)
    report = {
        'check': 'Click the launcher button and observe which Android activity resumes',
        'expected_server': '80.66.71.10:5125',
        'resumed_activities': resumed,
        'external_client_foreground': handed_off,
        'server_login': 'NOT_TESTED',
        'game_world': 'NOT_TESTED',
        'barvikha_compatibility': 'UNCONFIRMED',
    }
    (out / 'result.json').write_text(json.dumps(report, indent=2), encoding='utf-8')
    if not handed_off:
        raise RuntimeError('ReSA did not become the foreground activity; inspect screenshots and logs')
finally:
    try:
        (out / 'logcat.txt').write_text(adb('logcat', '-d', '-t', '2500'), encoding='utf-8')
    except Exception:
        pass
