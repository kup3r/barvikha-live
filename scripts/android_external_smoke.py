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


def tap_node(root, predicate):
    if root is None:
        return False
    for node in root.iter('node'):
        if predicate(node):
            bounds = list(map(int, re.findall(r'\d+', node.get('bounds', ''))))
            if len(bounds) == 4 and bounds[2] > bounds[0] and bounds[3] > bounds[1]:
                x1, y1, x2, y2 = bounds
                adb('shell', 'input', 'tap', str((x1 + x2) // 2), str((y1 + y2) // 2))
                return True
    return False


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
    root = capture('03-resa-after-handoff')
    # Android's first-run fullscreen tip and permission prompts can cover ReSA.
    # Inspect each actual UI dump, dismiss the tip and decline unnecessary access.
    for attempt in range(5):
        dismissed = tap_node(root, lambda n: n.get('package') == 'android' and n.get('text') == 'Got it')
        if not dismissed:
            dismissed = tap_node(root, lambda n: n.get('resource-id') == 'com.android.permissioncontroller:id/permission_deny_button')
        if not dismissed:
            break
        time.sleep(2)
        root = capture(f'04-dismiss-system-{attempt}')
    texts = [n.get('text', '') or n.get('content-desc', '') for n in root.iter('node')] if root is not None else []
    (out / 'resa-visible-text.txt').write_text('\n'.join(texts), encoding='utf-8')
    selection_seen = any('80.66.71.10:5125' in text for text in texts)
    selected = selection_seen and tap_node(root, lambda n: n.get('package') == 'com.alyn.resamp'
                                          and (n.get('text') == 'Select' or n.get('content-desc') == 'Select'))
    if selected:
        time.sleep(5)
        root = capture('05-server-selected')
    play_actions = 0
    for attempt in range(2):
        if not selected:
            break
        clicked = tap_node(root, lambda n: n.get('package') == 'com.alyn.resamp'
                           and (n.get('text') in ['Play', 'Join', 'Connect']
                                or n.get('content-desc', '').split('\n')[0] in ['Play', 'Join', 'Connect'])
                           and n.get('clickable') == 'true')
        if not clicked:
            break
        play_actions += 1
        time.sleep(15)
        root = capture(f'06-play-attempt-{attempt}')
    if play_actions:
        time.sleep(30)
        root = capture('07-client-result')
    if root is not None:
        final_text = [n.get('text', '') or n.get('content-desc', '') for n in root.iter('node')]
        (out / 'resa-final-text.txt').write_text('\n'.join(final_text), encoding='utf-8')
    activities = adb('shell', 'dumpsys', 'activity', 'activities')
    (out / 'activities.txt').write_text(activities, encoding='utf-8')
    resumed = [line for line in activities.splitlines() if 'ResumedActivity' in line or 'mResumedActivity' in line]
    handed_off = any('com.alyn.resamp' in line for line in resumed)
    report = {
        'check': 'Click the launcher button and observe which Android activity resumes',
        'expected_server': '80.66.71.10:5125',
        'resumed_activities': resumed,
        'external_client_foreground': handed_off,
        'expected_server_shown_in_client': selection_seen,
        'server_selected': bool(selected),
        'play_actions': play_actions,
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
