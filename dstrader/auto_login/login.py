import pyautogui
import time
import dstrader
import datetime
import sys

mode='needs to be provided'

if len(sys.argv) > 1:
    mode=sys.argv[1]

if mode != 'live' and mode != 'paper':
    dstrader.logError('Mode (' + mode + ') must be live|paper')
    quit()

dstrader.setLogModule('auto_login')
dstrader.logInfo('Mode ' + mode)
altmode = 'paper' if mode == 'live' else 'live'

dstrader.loadProperties()

def someLoginIsUp():
    # detect if any login screen is up (paper or live)
    return (dstrader.isUp('login_' + mode + '_'+mode) or
            dstrader.isUp('login_' + mode + '_'+mode + '2') or
            dstrader.isUp('login_' + altmode + '_'+altmode) or
            dstrader.isUp('login_' + altmode + '_'+altmode + '2'))

def isMainScreenUp():
    """Detect main TWS screen via image OR pixel fallback (handles image version mismatches)."""
    if dstrader.isUpMulti(['main_menu_file', 'main_menu_file2']):
        return True
    # Pixel fallback: TWS menu bar has non-dark text at (20, 42); login/loading screens are dark there
    screen = pyautogui.screenshot()
    px = screen.getpixel((20, 42))
    if sum(px[:3]) > 50:
        dstrader.logInfo(f"main_menu_file detected via pixel fallback at (20,42)={px}")
        return True
    return False

firstTime = True
if (not isMainScreenUp()):
    while (not someLoginIsUp()):
        dstrader.logInfo('waiting for any login screen')
        time.sleep(2)
        dstrader.logDownScreens()
    dstrader.logInfo('Found some login screen')

last_resend_click_time = None
resend_interval_minutes = 3
resend_attempt_count = 0
max_resend_attempts = 3

while (not isMainScreenUp()):

    # if some login is up, and its the wrong one, click on the right one
    if (someLoginIsUp() and not dstrader.isUpMulti(['login_'+mode+'_'+mode, 'login_'+mode+'_'+mode+'2'])):
        dstrader.logInfo('Wrong login, clicking on the right one')
        while (not dstrader.isUpMulti(['login_'+mode+'_'+mode, 'login_'+mode+'_'+mode+'2'])):
            dstrader.clickOrQuitMulti(['login_'+altmode+'_'+mode, 'login_'+altmode+'_'+mode+'2'])
            time.sleep(1)

    # if the login is up, type the password and click on login
    # NOTE: it times out after 3~5 minutes
    if (dstrader.isUpMulti(['login_'+mode+'_'+mode, 'login_'+mode+'_'+mode+'2'])):
        if (firstTime):
            # Click username field - try image first, fall back to coordinate (735, 358)
            # Note: image may not match when field is pre-filled; coordinate always works
            if not dstrader.clickMulti(['login_'+mode+'_username', 'login_'+mode+'_username2']):
                dstrader.logInfo('Username field not found by image - clicking coordinate (735, 358)')
                pyautogui.click(735, 358)
            time.sleep(0.3)
            # Select all existing text before typing (handles pre-filled username)
            pyautogui.hotkey('ctrl', 'a')
            pyautogui.write(dstrader.loginUser(), interval=0.03)
            time.sleep(0.2)
            # Explicitly click password field (more reliable than Tab)
            dstrader.logInfo('Clicking password field coordinate (735, 397)')
            pyautogui.click(735, 397)
            time.sleep(0.2)
            pyautogui.hotkey('ctrl', 'a')

        if not firstTime:
            # On retry iterations TWS clears the password field but doesn't auto-focus it.
            # Explicitly click the password field so keystrokes go to the right place.
            dstrader.logInfo('Retry: clicking password field coordinate (735, 397)')
            pyautogui.click(735, 397)
            time.sleep(0.2)
            pyautogui.hotkey('ctrl', 'a')

        firstTime = False
        pyautogui.write(dstrader.loginPassword(), interval=0.03)

        # Click login button - try image first, fall back to coordinate
        if not dstrader.clickMulti(['login_'+mode+'_login', 'login_'+mode+'_login2']):
            dstrader.logInfo('Login button not found by image - clicking coordinate (682, 485)')
            pyautogui.click(682, 485)
        dstrader.logInfo('Logging in... waiting for main screen')
    else:
        dstrader.logInfo('hmm, no login or main screen, lets wait')

    # if login shows up, we have to loop to type pw
    # if main shows up, we are done
    # if something else, we should wait
    while (not (isMainScreenUp() or someLoginIsUp())):
        dstrader.logInfo('Waiting for main screen or any login screen')
        time.sleep(1)

        if dstrader.isUp('dlg_paper'):
            dstrader.clickOrQuit('dlg_paper_button')
            time.sleep(4)

        if dstrader.isUp('dlg_session'):
            dstrader.clickOrQuit('dlg_session_accept')

        if (dstrader.isUp('dlg_bidask')):
            dstrader.clickOrQuit('dlg_bidask')

    # Check if it's time to click on "Resend Notification"
    # Only try if main screen is not up yet (avoid clicking when already logged in)
    if not isMainScreenUp():
        current_time = datetime.datetime.now()
        if (last_resend_click_time is None
            or (current_time - last_resend_click_time).total_seconds() >= (resend_interval_minutes * 60)):

            if dstrader.clickMulti(['login_resend_notification', 'login_resend_notification2']):
                dstrader.logInfo('Clicked resend notification')
                resend_attempt_count = 0  # Reset on success
            else:
                resend_attempt_count += 1
                dstrader.logInfo(f'Resend notification not found (attempt {resend_attempt_count}/{max_resend_attempts})')

                if resend_attempt_count >= max_resend_attempts:
                    dstrader.logError(f'Failed to find resend notification after {max_resend_attempts} attempts')
                    dstrader.logDownScreens()
                    pyautogui.screenshot('tmp/tws_err_resend.png')
                    quit()

            last_resend_click_time = current_time
            dstrader.logDownScreens()

        dstrader.logInfo('Waiting for 2FA, will retry resend notification if needed')

if dstrader.isUp('dlg_paper'):
    dstrader.clickOrQuit('dlg_paper_button')
    time.sleep(4)

if dstrader.isUp('dlg_session'):
    dstrader.clickOrQuit('dlg_session_accept')

if (dstrader.isUp('dlg_bidask')):
    dstrader.clickOrQuit('dlg_bidask')

dstrader.logInfo('Main screen found!')
dstrader.enableApi()
