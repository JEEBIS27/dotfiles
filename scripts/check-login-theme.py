#!/usr/bin/env python3
"""Render the built SDDM theme and exercise submission without authenticating.
Requires PySide6 (including QtQuick.VirtualKeyboard); argv[1] is the theme dir.
This does not test PAM, real login, or physical display rotation.
"""
import os
import sys
from pathlib import Path
# A live Wayland session can override the test window's size and focus, and
# Qt 6 consults QT_IM_MODULES before the singular QT_IM_MODULE.
os.environ.update(QT_QPA_PLATFORM='offscreen', QT_QUICK_BACKEND='software',
                  QT_QUICK_CONTROLS_STYLE='Basic', QT_IM_MODULES='qtvirtualkeyboard',
                  QT_IM_MODULE='qtvirtualkeyboard')
os.environ.setdefault('GSETTINGS_BACKEND', 'memory')
from PySide6.QtCore import QAbstractListModel, QObject, QPointF, Property, Qt, Signal, Slot, QUrl, QMetaObject, Q_ARG
from PySide6.QtGui import QGuiApplication
from PySide6.QtQuick import QQuickView
from PySide6.QtTest import QTest

class Model(QAbstractListModel):
    def __init__(self, names):
        super().__init__()
        self.names = names
    def rowCount(self, parent=None):
        return len(self.names)
    def roleNames(self):
        return {int(Qt.UserRole) + 1: b'name'}
    def data(self, index, role):
        if index.isValid() and role == int(Qt.UserRole) + 1:
            return self.names[index.row()]
    @Property(int, constant=True)
    def lastIndex(self):
        return 1

class Proxy(QObject):
    loginFailed = Signal()
    canPowerOff = Property(bool, lambda self: True, constant=True)
    canReboot = Property(bool, lambda self: True, constant=True)
    canSuspend = Property(bool, lambda self: True, constant=True)
    def __init__(self):
        super().__init__()
        self.calls = []
        self.power_calls = []
    @Slot(str, str, int)
    def login(self, user, password, session):
        self.calls.append((user, password, session))
    @Slot()
    def powerOff(self):
        raise AssertionError('Unexpected power action')
    @Slot()
    def reboot(self):
        self.power_calls.append('reboot')
    @Slot()
    def suspend(self):
        raise AssertionError('Unexpected power action')

app = QGuiApplication(sys.argv)
proxy = Proxy()
users = Model(['other', 'jeebis'])
sessions = Model(['other', 'Hyprland (UWSM)'])
view = QQuickView()
view.setResizeMode(QQuickView.SizeRootObjectToView)
for name, value in [('sddm', proxy), ('userModel', users), ('sessionModel', sessions)]:
    view.rootContext().setContextProperty(name, value)
view.setSource(QUrl.fromLocalFile(str(Path(sys.argv[1], 'Main.qml').resolve())))
assert view.status() == QQuickView.Ready, view.errors()
view.resize(1920, 1200)
view.show()
view.requestActivate()
QTest.qWait(1200)
root = view.rootObject()
lock = root.findChild(QObject, 'tideLoginView')
artwork = Path(__file__).resolve().parents[1] / 'files/desktop/backgrounds/afterglow.png'
lock.setProperty('wallpaperPath', str(artwork))
QTest.qWait(600)
wallpaper = lock.findChild(QObject, 'lockWallpaper')
assert wallpaper.property('visible') and wallpaper.property('progress') == 1
password = root.findChild(QObject, 'passwordInput')
assert password is not None
user_menu = root.findChild(QObject, 'loginUser')
session_menu = root.findChild(QObject, 'loginSession')
assert user_menu.property('selectedName') == 'jeebis'
assert session_menu.property('selectedIndex') == 1
avatar = root.findChild(QObject, 'loginAvatar')
session_button = root.findChild(QObject, 'loginSessionButton')
assert avatar is not None and session_button is not None

def click(item):
    center = item.mapToScene(QPointF(item.width() / 2, item.height() / 2)).toPoint()
    QTest.mouseClick(view, Qt.LeftButton, pos=center)

if lock.property('compact'):
    toggle = lock.findChild(QObject, 'toggleGlances')
    assert toggle.property('visible') and not lock.property('detailsVisible')
    click(toggle)
    assert lock.property('detailsVisible')
    click(toggle)
    assert not lock.property('detailsVisible')

click(avatar)
QTest.qWait(250)
assert user_menu.property('opened')
QTest.keyClick(view, Qt.Key_Down)
QTest.keyClick(view, Qt.Key_Return)
QTest.qWait(250)
assert user_menu.property('selectedName') == 'other'
user_menu.setProperty('selectedIndex', 1)
click(session_button)
QTest.qWait(250)
assert session_menu.property('opened')
QTest.keyClick(view, Qt.Key_Down)
QTest.keyClick(view, Qt.Key_Return)
QTest.qWait(250)
assert session_menu.property('selectedIndex') == 0
session_menu.setProperty('selectedIndex', 1)

keyboard = root.findChild(QObject, 'loginKeyboard')
assert not keyboard.property('visible')
click(root.findChild(QObject, 'loginKeyboardButton'))
QTest.qWait(250)
assert keyboard.property('visible')
QGuiApplication.inputMethod().hide()
QTest.qWait(250)
assert not keyboard.property('visible')
password.setProperty('text', 'test-only-not-a-real-password')
QTest.keyClick(view, Qt.Key_Return)
QTest.qWait(100)
assert proxy.calls == [('jeebis', 'test-only-not-a-real-password', 1)]
assert password.property('text') == ''
assert root.property('authenticating')
QMetaObject.invokeMethod(root, 'submit', Q_ARG(str, ''))
assert len(proxy.calls) == 1, 'Duplicate submission while busy'
proxy.loginFailed.emit()
QTest.qWait(100)
assert not root.property('authenticating') and password.property('enabled')
assert root.property('failureMessage')
# No theme-side password requirement: the daemon/PAM decides empty-password auth.
QMetaObject.invokeMethod(root, 'submit', Q_ARG(str, ''))
assert proxy.calls[-1] == ('jeebis', '', 1)
proxy.loginFailed.emit()
root.setProperty('failureMessage', '')
power_actions = root.findChild(QObject, 'powerActions')
reboot = next(item for item in power_actions.childItems() if item.objectName() == 'power-reboot')
click(reboot)
assert reboot.property('armed') and not proxy.power_calls
click(reboot)
assert not reboot.property('armed') and proxy.power_calls == ['reboot']
lock.setProperty('accountSelectable', False)
for width, height in [(1920, 1080), (1920, 1200), (1200, 1920), (1280, 720)]:
    view.resize(width, height)
    QTest.qWait(300)
    assert root.findChild(QObject, 'clockCard') is not None
    assert root.findChild(QObject, 'profileCard') is not None
    assert password.property('width') <= width
    assert not lock.property('compact') or lock.property('inlineProfile')
    point = password.mapToScene(QPointF(0, 0))
    assert 0 <= point.x() < width and 0 <= point.y() < height
    image = view.grabWindow()
    assert not image.isNull()
    if os.environ.get('JEEBIS_THEME_PREVIEW'):
        image.save(os.environ['JEEBIS_THEME_PREVIEW'] + f'-{width}x{height}.png')
print('QML loaded; landscape/portrait rendered; account, session, keyboard, login, retry, and power confirmation passed.')
view.close()
