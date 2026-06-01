import pyautogui
import subprocess
import time
import dstrader

dstrader.setLogModule('runtime_dlgs')
pyautogui.screenshot('tmp/runtime_dlg_start.png')

def isTwsRunning():
    """Check if the TWS Java process is still alive."""
    result = subprocess.run(['pgrep', '-f', 'jts4launch'], capture_output=True)
    return result.returncode == 0

dstrader.logInfo("Starting runtime dialog clicker — will exit when TWS process ends")

# Track whether we called enableApi already this session
api_enabled = False

while isTwsRunning():
    time.sleep(10)

    found_menu_file_exit = dstrader.isUp('menu_file_exit')
    if found_menu_file_exit:
        dstrader.logInfo("menu_file_exit detected — TWS is shutting down, exiting loop")
        break

    found_main_menu_file = dstrader.isUpMulti(['main_menu_file', 'main_menu_file2'])
    # Fallback: check pixel at known menu bar location - TWS main screen has text there
    # Login screen and 2FA screen are dark at this location
    if not found_main_menu_file:
        screen = pyautogui.screenshot()
        px = screen.getpixel((20, 42))
        if sum(px[:3]) > 50:  # Any non-black pixel = TWS main screen
            dstrader.logInfo(f"main_menu_file detected via pixel fallback at (20,42)={px}")
            found_main_menu_file = True

    # API Security Settings Updated dialog — must handle before enabling API
    found_dlg_api_security_config = dstrader.isUp('dlg_api_security_config')
    found_dlg_api_security_ok = dstrader.isUp('dlg_api_security_ok')

    found_dlg_crypto_transmit = dstrader.isUp('dlg_crypto_transmit')
    found_dlg_crypto_transmit2 = dstrader.isUp('dlg_crypto_transmit2')
    found_dlg_paper = dstrader.isUp('dlg_paper')
    found_dlg_session = dstrader.isUp('dlg_session')
    found_dlg_bidask = dstrader.isUp('dlg_bidask')
    found_dlg_crypto = dstrader.isUp('dlg_crypto')

    # new crypto warns & dialog as of 2024-01-01
    found_dlg_crypto_transmit_blue = dstrader.isUp('dlg_crypto_transmit_blue')
    found_dlg_crypto_cashqty = dstrader.isUp('dlg_crypto_cashqty')
    found_dlg_crypto_paxos = dstrader.isUp('dlg_crypto_paxos')  # "Cryptocurrency order confirmation" variant
    found_dlg_crypto_checkbox = dstrader.isUp('dlg_crypto_checkbox')
    found_dlg_crypto_override = dstrader.isUp('dlg_crypto_override')

    # Handle dialogs in priority order
    if found_dlg_api_security_config or found_dlg_api_security_ok:
        # API Security dialog appeared — use enableApi() which handles it and enables ActiveX
        dstrader.logInfo("API Security dialog detected — calling enableApi()")
        dstrader.enableApi()
        api_enabled = True
    elif found_main_menu_file and not api_enabled:
        # Main screen is up but we haven't enabled the API yet — do it now
        dstrader.logInfo("Main screen up, API not yet enabled — calling enableApi()")
        dstrader.enableApi()
        api_enabled = True
    elif found_dlg_crypto_transmit_blue:
        dstrader.clickOrQuit('dlg_crypto_transmit_blue')
    elif (found_dlg_crypto_cashqty or found_dlg_crypto_paxos) and found_dlg_crypto_checkbox:
        # Cryptocurrency confirmation dialog with "Don't display again" checkbox
        # Multiple variants: cashqty (fractions warning) or paxos (general crypto confirmation)
        # 1. First check the checkbox to suppress future dialogs
        dstrader.clickOrQuit('dlg_crypto_checkbox')
        time.sleep(1)  # Wait for checkbox to be checked
        # 2. Then click Transmit to submit the order
        dstrader.clickOrQuitMulti(['dlg_crypto_transmit', 'dlg_crypto_transmit2'])
    elif found_dlg_crypto_override:
        dstrader.clickOrQuit('dlg_crypto_override')
    elif found_dlg_crypto_transmit or found_dlg_crypto_transmit2:
        # Transmit button without checkbox (already suppressed or different dialog variant)
        dstrader.clickOrQuitMulti(['dlg_crypto_transmit', 'dlg_crypto_transmit2'])
    elif found_dlg_paper:
        dstrader.clickOrQuit('dlg_paper_button')
        time.sleep(2)
    elif found_dlg_session:
        dstrader.clickOrQuit('dlg_session_accept')
    elif found_dlg_bidask:
        dstrader.clickOrQuit('dlg_bidask')
    elif found_dlg_crypto:
        dstrader.clickOrQuit('dlg_crypto_start')
    else:
        pyautogui.screenshot('tmp/runtime_dlg.png')

    dstrader.logDownScreens()


dstrader.logInfo("TWS process ended, runtime dialog clicker done!")
pyautogui.screenshot('tmp/runtime_dlg_end.png')
