import os
import pyautogui
import time
import dstrader
from os import listdir
from os.path import isfile, join
import re
from pprint import pprint
import sys

dstrader.logInfo("Saving screenshot")
pyautogui.screenshot('tmp/test_start.png')

mypath = os.environ.get('DSTRADER_IMAGES_DIR', '/root/dstrader-secrets/images')
onlyfiles = [f for f in listdir(mypath) if isfile(join(mypath, f))]

if len(sys.argv) > 1:
    file = sys.argv[1]
    if (dstrader.isUp(file)):
        dstrader.logInfo(file + " UP")
    else:
        dstrader.logInfo(file + " DOWN")

else:
    # sort files by name
    onlyfiles.sort()
    for file in onlyfiles:
        matchObj = re.match(r'tws_(.*)\.png', file, re.M|re.I)
        if (matchObj):
            file = matchObj.group(1)
            if (dstrader.isUp(file)):
                dstrader.logInfo(file + " UP")
            else:
                dstrader.logInfo(file + " DOWN")
