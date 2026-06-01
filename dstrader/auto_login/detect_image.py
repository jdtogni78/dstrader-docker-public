import os
import pyautogui
import dstrader
import sys

IMAGES_DIR = os.environ.get('DSTRADER_IMAGES_DIR', '/root/dstrader-secrets/images')

img = sys.argv[1]
print(f"pyautogui.locateOnScreen({img})")
print(pyautogui.locateOnScreen(img))
what = img.replace('.png', '').replace(os.path.join(IMAGES_DIR, 'tws_'), '').replace('tws_', '')
print(f"dstrader.isUp({what})")
dstrader.isUp(what)
