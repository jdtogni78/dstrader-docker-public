import pyautogui
import time
import dstrader
from os import listdir
from os.path import isfile, join
import re
from pprint import pprint
import sys

dstrader.logInfo("Saving screenshot")

# use the arg as the filename
if len(sys.argv) > 1:
    filename = sys.argv[1]
else:
    filename = 'tmp/screenshot.png'

pyautogui.screenshot(filename)

print("Saved screenshot to " + filename)
