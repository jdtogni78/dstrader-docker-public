import pyautogui
import time
import dstrader

dstrader.setLogModule('logout')
pyautogui.screenshot('tmp/logout_start.png')
exitUp = dstrader.isUpMulti(['menu_file_exit', 'menu_file_exit2'])
while (not exitUp):
    if dstrader.isUp('dlg_crypto'):
        dstrader.clickOrQuit('dlg_crypto_start')
        time.sleep(1)

    if (dstrader.isUpMulti(['main_menu_file', 'main_menu_file2'])):
        dstrader.clickOrQuitMulti(['main_menu_file', 'main_menu_file2'])
        time.sleep(1)

    exitUp = dstrader.isUpMulti(['menu_file_exit', 'menu_file_exit2'])
    if (exitUp):
        pyautogui.write('exit')
        pyautogui.hotkey('down')
        pyautogui.hotkey('enter')

    time.sleep(1)

while (dstrader.isUpMulti(['menu_file_exit', 'menu_file_exit2']) 
       or dstrader.isUpMulti(['main_menu_file', 'main_menu_file2'])):
    time.sleep(1)

dstrader.logInfo("ui is gone, we are done!")
pyautogui.screenshot('tmp/logout_end.png')
