"""Show one local approval link as a QR code until the owner closes its pipe."""
import os
import re
import resource
import select
import sys

import gi
import segno

gi.require_version("Gtk", "4.0")
gi.require_version("Gdk", "4.0")
from gi.repository import Gdk, Gio, GLib, Gtk, Pango

APP_ID = "org.jeebis.PhoneApproval"
LABEL = r"[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?"
LINK = re.compile(rf"(https://{LABEL}\.{LABEL}\.ts\.net)(?:/[a-zA-Z0-9/_-]*)?#[a-zA-Z0-9._~:/=&-]+")
STYLE = b"""
window.phone-approval .heading { font-size: 1.45em; font-weight: 700; }
window.phone-approval .origin { font-size: 1.03em; font-weight: 600; }
window.phone-approval .qr { background: white; border-radius: 18px; padding: 8px; }
window.phone-approval .curtain { background: alpha(currentColor, .055); border-radius: 18px; }
window.phone-approval .warning { font-size: .95em; }
window.phone-approval .warning image { color: @warning_color; }
window.phone-approval button.toggle { border-radius: 22px; padding: 10px 22px; font-weight: 600; }
"""


def qr_texture(link):
    qr = segno.make_qr(link, error="m")
    scale = max(1, 252 // qr.symbol_size()[0])
    width = qr.symbol_size(scale=scale)[0]
    colors = (b"\xff\xff\xff" * scale, b"\x10\x1b\x31" * scale)
    pixels = b"".join(b"".join(colors[bit] for bit in row) * scale for row in qr.matrix_iter())
    return Gdk.MemoryTexture.new(width, width, Gdk.MemoryFormat.R8G8B8, GLib.Bytes.new(pixels), width * 3)


def read_code():
    # An unbuffered stream leaves a coalesced close message visible to GLib.
    with os.fdopen(0, "rb", buffering=0, closefd=False) as stream:
        line = stream.readline(513)
    if len(line) > 512 or not line.endswith(b"\n"):
        raise ValueError
    link = line[:-1].decode("ascii")
    match = LINK.fullmatch(link)
    if not match:
        raise ValueError
    return match[1], qr_texture(link)


def text(label, css=None):
    widget = Gtk.Label(label=label, justify=Gtk.Justification.CENTER, wrap=True,
                       wrap_mode=Pango.WrapMode.WORD_CHAR, max_width_chars=46)
    if css:
        widget.add_css_class(css)
    return widget


def icon_row(icon, label, css=None):
    row = Gtk.Box(spacing=7, halign=Gtk.Align.CENTER)
    if css:
        row.add_css_class(css)
    row.append(Gtk.Image.new_from_icon_name(icon))
    row.append(text(label))
    return row


def show(app, origin, texture):
    window = Gtk.ApplicationWindow(application=app, title="Jeebis Island", resizable=False)
    window.add_css_class("phone-approval")
    provider = Gtk.CssProvider()
    provider.load_from_data(STYLE)
    Gtk.StyleContext.add_provider_for_display(window.get_display(), provider, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)
    header = Gtk.HeaderBar()
    header.set_decoration_layout(":close")
    window.set_titlebar(header)

    column = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=12, margin_start=28, margin_end=28,
                     margin_top=18, margin_bottom=22)
    window.set_child(column)
    column.append(text("スマホで確認", "heading"))
    column.append(icon_row("channel-secure-symbolic", origin, "origin"))

    # Keep the QR out of the initial frame, even in a shared desktop session.
    stack = Gtk.Stack(halign=Gtk.Align.CENTER, width_request=268, height_request=268)
    curtain = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=14, valign=Gtk.Align.FILL)
    curtain.add_css_class("curtain")
    icon = Gtk.Image(icon_name="auth-fingerprint-symbolic", pixel_size=54, vexpand=True, valign=Gtk.Align.END)
    curtain.append(icon)
    label = text("画面共有や録画を停止してから\nコードを表示してください。")
    label.set_vexpand(True)
    label.set_valign(Gtk.Align.START)
    curtain.append(label)
    stack.add_named(curtain, "hidden")
    picture = Gtk.Picture(paintable=texture, content_fit=Gtk.ContentFit.SCALE_DOWN,
                          alternative_text="スマホで読み取る認証用の QR コード")
    picture.add_css_class("qr")
    stack.add_named(picture, "visible")
    column.append(stack)
    column.append(text("スマホのカメラで読み取り、接続先と\n操作内容を確認してください。"))
    column.append(icon_row("dialog-warning-symbolic", "このコードをほかの人に見せないでください。", "warning"))

    toggle = Gtk.Button(halign=Gtk.Align.CENTER)
    toggle.add_css_class("toggle")

    def reveal(visible):
        stack.set_visible_child_name("visible" if visible else "hidden")
        if visible:
            toggle.remove_css_class("suggested-action")
            toggle.set_child(icon_row("view-conceal-symbolic", "コードを隠す"))
        else:
            toggle.add_css_class("suggested-action")
            toggle.set_child(icon_row("view-reveal-symbolic", "QR コードを表示"))

    reveal(False)
    toggle.connect("clicked", lambda button: reveal(stack.get_visible_child_name() == "hidden"))
    column.append(toggle)

    def key_pressed(controller, keyval, keycode, state):
        if keyval != Gdk.KEY_Escape:
            return False
        window.close()
        return True

    def finish(fd, condition):
        window.close()
        return GLib.SOURCE_REMOVE

    controller = Gtk.EventControllerKey()
    controller.connect("key-pressed", key_pressed)
    window.add_controller(controller)
    GLib.io_add_watch(0, GLib.PRIORITY_HIGH, GLib.IO_IN | GLib.IO_HUP | GLib.IO_ERR | GLib.IO_NVAL, finish)
    window.present()
    toggle.grab_focus()


def main():
    resource.setrlimit(resource.RLIMIT_CORE, (0, 0))
    if len(sys.argv) != 1 or os.isatty(0):
        return 2
    try:
        origin, texture = read_code()
    except (OSError, ValueError):
        return 2
    if select.select([0], [], [], 0)[0]:
        return 0
    # GTK Wayland uses the process name for a non-unique application. Keep
    # the compositor's screen-capture exclusion specific to this window.
    GLib.set_prgname(APP_ID)
    app = Gtk.Application(application_id=APP_ID, flags=Gio.ApplicationFlags.NON_UNIQUE)
    app.connect("activate", show, origin, texture)
    return app.run([])


if __name__ == "__main__":
    sys.exit(main())
