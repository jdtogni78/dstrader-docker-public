#!/usr/bin/python
import configparser
import pyautogui
import time
import os
from datetime import datetime

import pyscreeze
pyscreeze.USE_IMAGE_NOT_FOUND_EXCEPTION = False

# pyautogui reference images live in the dstrader-secrets companion (some
# contain real account-number text). Override with DSTRADER_IMAGES_DIR.
IMAGES_DIR = os.environ.get('DSTRADER_IMAGES_DIR', '/root/dstrader-secrets/images')

logModule = 'default'
downScreens = {}

def setLogModule(module):
    global logModule
    logModule = module

def log(type, message):
    global logModule
    today = datetime.now()
    print("[AUTO-LOGIN-" + logModule + "] " + today.strftime("%Y-%m-%d %H:%M:%S ") + type + " " + message)

def logInfo(message):
    log("INFO ", message)

def logError(message):
    log("ERROR", message)

def validateProperties():
    state = True
    state = state and getProperty('login', 'user', False)
    state = state and getProperty('login', 'password', False)
    return state

def getProperty(session, property, quiet=True):
    global config
    value = config.get(session, property)
    if (value == None):
        quiet or logError('Cannot find ' + session + '.' + property + ' on ' + propFile)
        return False
    return value

def loginUser():
    return getProperty('login', 'user')

def loginPassword():
    return getProperty('login', 'password')

def click(png):
    logInfo("Clicking on " + png)
    loc = pyautogui.locateOnScreen(os.path.join(IMAGES_DIR, 'tws_' + png + '.png'))
    if loc is None:
        raise TypeError("Image not found for click: " + png)
    pyautogui.click(pyautogui.center(loc))


def isUpMulti(pngs):
    for png in pngs:
        if isUp(png):
            return True
    return False

def isUp(png):
    up = pyautogui.locateOnScreen(os.path.join(IMAGES_DIR, 'tws_' + png + '.png')) != None
    if (not up):
        # logInfo(png + " isUp: " + str(up))
        downScreens[png] = up
    else:
        logInfo(png + " isUp: " + str(up))
    return up

def logDownScreens():
    global downScreens
    downScreensStr = ""
    for key, value in downScreens.items():
        downScreensStr += key + " "
    logInfo("Down screens: " + downScreensStr)
    downScreens = {}

def clickOrQuit(png):
    """Locate image once and click it. Quits if image not found (avoids race condition)."""
    loc = pyautogui.locateOnScreen(os.path.join(IMAGES_DIR, 'tws_' + png + '.png'))
    if loc is not None:
        logInfo("Clicking on " + png)
        pyautogui.click(pyautogui.center(loc))
    else:
        logError("Cant click on " + png)
        pyautogui.screenshot('tmp/tws_err.png')
        quit()

def clickOrQuitMulti(pngs):
    """Locate first matching image and click it. Quits if none found (avoids race condition)."""
    for png in pngs:
        loc = pyautogui.locateOnScreen(os.path.join(IMAGES_DIR, 'tws_' + png + '.png'))
        if loc is not None:
            logInfo(png + " isUp: True")
            logInfo("Clicking on " + png)
            pyautogui.click(pyautogui.center(loc))
            return
    logError("Cannot click on any of:")
    for png in pngs:
        logError(" * " + png)
    pyautogui.screenshot('tmp/tws_err.png')
    quit()

def clickMulti(pngs):
    """Locate first matching image and click it. Returns True if clicked, False if none found."""
    for png in pngs:
        loc = pyautogui.locateOnScreen(os.path.join(IMAGES_DIR, 'tws_' + png + '.png'))
        if loc is not None:
            logInfo(png + " isUp: True")
            logInfo("Clicking on " + png)
            pyautogui.click(pyautogui.center(loc))
            return True
    logInfo("None of the following screens are up: " + ", ".join(pngs))
    return False

def enableApi():
    """Ensure API is enabled via File > Global Configuration > API > Settings.
    Called unconditionally after every TWS login to guarantee ActiveX is enabled.
    Also handles the API Security Settings Updated dialog if it appears.
    Non-fatal: if any navigation step fails, logs a warning and continues."""
    import time
    import pyautogui

    # Handle API Security Settings Updated dialog if present.
    # "Go to Global Configuration" opens Global Config directly on API Settings page.
    # Fall back to "OK" (dismiss only) if that button isn't found.
    if isUp('dlg_api_security_config'):
        logInfo("API Security dialog detected - clicking Go to Global Configuration")
        clickOrQuit('dlg_api_security_config')
        time.sleep(3)  # Wait for Global Config to open
        # Global Config should now be on API Settings page - just enable checkbox & OK
        _enableApiCheckboxAndSave()
        return
    elif isUp('dlg_api_security_ok'):
        logInfo("API Security dialog detected - dismissing with OK")
        clickOrQuit('dlg_api_security_ok')
        time.sleep(1)

    logInfo("Enabling API via Global Configuration")
    time.sleep(2)

    try:
        # Open File menu - click at known coordinate (File is always at top-left)
        # Try image first; if not found, click coordinate x=20, y=42
        if isUpMulti(['main_menu_file', 'main_menu_file2']):
            clickOrQuitMulti(['main_menu_file', 'main_menu_file2'])
        else:
            logInfo("File menu image not found - clicking coordinate (20, 42)")
            pyautogui.click(20, 42)
        time.sleep(1)

        # Click Global Configuration in File menu
        # Try image first; if not found, click coordinate y=136
        if isUp('menu_global_config'):
            clickOrQuit('menu_global_config')
        else:
            logInfo("Global Config image not found - clicking coordinate (100, 136)")
            pyautogui.click(100, 136)
        time.sleep(2)

        # Navigate to API > Settings in tree - try image, fallback to coordinates
        # The Global Config dialog tree: API is at ~(87, 265), Settings at ~(127, 292)
        if isUp('config_api'):
            clickOrQuit('config_api')
        else:
            logInfo("config_api image not found - clicking coordinate (87, 265)")
            pyautogui.click(87, 265)
        time.sleep(1)

        if isUp('config_settings'):
            clickOrQuit('config_settings')
        else:
            logInfo("config_settings image not found - clicking coordinate (127, 292)")
            pyautogui.click(127, 292)
        time.sleep(1)

        _enableApiCheckboxAndSave()

    except SystemExit:
        logError("enableApi: navigation step failed - closing any open dialog and continuing")
        pyautogui.press('escape')
        time.sleep(0.5)

def _enableApiCheckboxAndSave():
    """Enable the ActiveX checkbox in the currently open Global Config API Settings page and save."""
    import time
    import pyautogui

    # Enable the checkbox if unchecked - try image, fallback to coordinate
    if isUp('config_activex_unchecked'):
        logInfo("Enable ActiveX checkbox is unchecked - enabling it")
        clickOrQuit('config_activex_unchecked')
        time.sleep(0.5)
    elif isUp('config_activex_checked'):
        logInfo("Enable ActiveX checkbox is already checked")
    else:
        # Check pixel at known checkbox location to determine state
        # Checkbox "Enable ActiveX" is at approximately x=163, y=163 in the dialog
        logInfo("ActiveX checkbox not found by image - checking pixel at (163, 163)")
        screen = pyautogui.screenshot()
        px = screen.getpixel((163, 163))
        logInfo(f"Pixel at checkbox location: {px}")
        # If pixel is dark (unchecked box background), try clicking it
        # If it's bright with checkmark, it's already checked
        if sum(px[:3]) < 200:
            logInfo("Checkbox appears unchecked - clicking coordinate (163, 163)")
            pyautogui.click(163, 163)
            time.sleep(0.5)
        else:
            logInfo("Checkbox appears checked - no action needed")

    # Save and close - try image, fallback to coordinate
    if isUp('config_ok'):
        clickOrQuit('config_ok')
    else:
        logInfo("OK button not found by image - clicking coordinate (211, 740)")
        pyautogui.click(211, 740)
    time.sleep(1)
    logInfo("API settings saved")

def loadProperties():
    # read prod from environment RUNTIME
    global config
    global propFile
    environment = os.environ.get('RUNTIME')
    propFile = '../' + environment + '/auto_login.properties'
    logInfo('Loading properties from ' + propFile)
    config.read(propFile)
    validateProperties() or quit()

def delete_old_files(directory_path, files_to_keep):
    try:
        # Validate that files_to_keep is a positive integer
        files_to_keep = int(files_to_keep)
        if files_to_keep < 0:
            raise ValueError("The number of files to keep must be a positive integer.")

        # List files by modification time in reverse order
        files = sorted(os.listdir(directory_path), key=lambda x: os.path.getmtime(os.path.join(directory_path, x)), reverse=True)

        # Identify files to delete
        files_to_delete = files[files_to_keep:]

        # Delete older files
        for file in files_to_delete:
            file_path = os.path.join(directory_path, file)
            os.remove(file_path)
            print(f"Deleted: {file}")

    except Exception as e:
        print(f"Error: {e}")
        sys.exit(1)


config = configparser.RawConfigParser()
