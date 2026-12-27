#!/usr/bin/env python3
"""Exercise the desktop's real theme catalog and Qt view on a private display."""
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile

os.environ.setdefault('QT_QUICK_BACKEND', 'software')
os.environ.update(QT_QPA_PLATFORM='offscreen', QT_IM_MODULES='', QT_IM_MODULE='')
from PySide6.QtCore import QObject, QPointF, Qt, QUrl
from PySide6.QtGui import QGuiApplication
from PySide6.QtQuick import QQuickView
from PySide6.QtTest import QTest

repo = Path(__file__).resolve().parents[1]
desktop = repo / 'packages/desktop'
assets = repo / 'files/desktop'


def catalog():
    with tempfile.TemporaryDirectory() as directory:
        folder = Path(directory)
        shell = folder / 'quickshell'
        shell.write_text('#!/bin/sh\nprintf "%s" "$JEEBIS_THEME_MENU" > "$HOME/catalog.json"\n')
        shell.chmod(0o755)
        config = folder / 'config.json'
        config.write_text(json.dumps({
            'backend': 'nixos', 'commands': {'quickshell': str(shell)},
            'presets': json.loads((assets / 'presets.json').read_text()),
            'themes': str(assets / 'themes'), 'backgrounds': str(assets / 'backgrounds'),
        }))
        state = folder / 'jeebis-desktop/current'
        state.mkdir(parents=True)
        (state / 'theme.name').write_text('afterglow\n')
        subprocess.run([sys.executable, '-B', desktop / 'desktopctl.py', '--config', config, 'theme', 'menu'],
                       check=True, env=os.environ | {'HOME': directory, 'XDG_STATE_HOME': directory})
        return json.loads((folder / 'catalog.json').read_text())


app = QGuiApplication(sys.argv)
view = QQuickView()
view.setInitialProperties({'catalog': catalog()})
view.setResizeMode(QQuickView.SizeRootObjectToView)
view.setSource(QUrl.fromLocalFile(str(desktop / 'theme-menu/ThemeMenu.qml')))
assert view.status() == QQuickView.Ready, view.errors()
view.resize(1920, 1080)
view.show()
view.requestActivate()
QTest.qWait(450)
root = view.rootObject()
chosen = []
root.chosen.connect(chosen.append)
root.cancelled.connect(lambda: chosen.append(None))


def item(name):
    result = root.findChild(QObject, name)
    assert result is not None, name
    return result


def key(code):
    QTest.keyClick(view, code)
    QTest.qWait(35)


def center(button):
    return button.mapToScene(QPointF(button.width()/2, button.height()/2)).toPoint()


def preview(name):
    QTest.qWait(360)
    if path := os.getenv('JEEBIS_THEME_PREVIEW'):
        assert view.grabWindow().save(f'{path}-{name}.png')


assert root.property('selected') == 'afterglow'
preview('afterglow')
key(Qt.Key_Right)
assert root.property('selected') == 'amane'
key(Qt.Key_Right)
assert root.property('selected') == 'hakuji'
preview('hakuji')
key(Qt.Key_Return)
assert chosen == ['hakuji']
key(Qt.Key_A)
key(Qt.Key_M)
assert root.property('selected') == 'amane'
key(Qt.Key_Z)
key(Qt.Key_Return)
assert not root.property('canChoose') and chosen == ['hakuji']
item('themeSearch').setProperty('text', '深翠')
key(Qt.Key_Return)
assert chosen == ['hakuji', 'shinsui']
item('themeSearch').setProperty('text', '')
key(Qt.Key_Escape)
assert chosen[-1] is None
QTest.qWait(120)
strip = item('themeStrip')
tiles = {child.objectName(): child for child in strip.property('contentItem').childItems()
         if child.objectName().startswith('preset-')}
before = list(chosen)
QTest.mouseClick(view, Qt.LeftButton, pos=center(tiles['preset-ember']))
assert root.property('selected') == 'ember' and chosen == before
QTest.mouseDClick(view, Qt.LeftButton, pos=center(tiles['preset-shinsui']))
QTest.mouseRelease(view, Qt.LeftButton, pos=center(tiles['preset-shinsui']))
assert chosen == before + ['shinsui']
QTest.mouseClick(view, Qt.LeftButton, pos=center(item('closeMenu')))
assert chosen[-1] is None
for width, height in [(1280, 720), (800, 480), (600, 950), (360, 640)]:
    view.resize(width, height)
    preview(str(width))
    sheet = item('themeSheet')
    assert 0 <= sheet.x() and sheet.x() + sheet.width() <= width
    assert 0 <= sheet.y() and sheet.y() + sheet.height() <= height
    button = item('applyTheme')
    QTest.mouseClick(view, Qt.LeftButton, pos=center(button))
    assert chosen[-1] == 'shinsui'
    QTest.mouseClick(view, Qt.LeftButton, pos=QPointF(4, 4).toPoint())
    assert chosen[-1] is None
print('PASS catalog, preview, keyboard, filtering, empty results, apply and cancel at five sizes')
view.close()
