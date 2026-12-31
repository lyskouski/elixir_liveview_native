#!/usr/bin/env python3
"""R-064: focus the X11 window titled argv[1] and press Ctrl+O with XTEST.

A fallback for ci/platform/linux/R-064.sh on machines where xdotool is
missing and cannot be installed (no passwordless sudo). It needs only the
standard library and libX11/libXtst, which every X server with GTK has.
Exits 1 when the window is not found within 20 seconds.
"""
import ctypes
import ctypes.util
import sys
import time

TITLE = sys.argv[1].encode() if len(sys.argv) > 1 else b"R-064 hotkeys"

x11 = ctypes.cdll.LoadLibrary(ctypes.util.find_library("X11") or "libX11.so.6")
xtst = ctypes.cdll.LoadLibrary(ctypes.util.find_library("Xtst") or "libXtst.so.6")

Window = ctypes.c_ulong
Display = ctypes.c_void_p

x11.XOpenDisplay.restype = Display
x11.XOpenDisplay.argtypes = [ctypes.c_char_p]
x11.XDefaultRootWindow.restype = Window
x11.XDefaultRootWindow.argtypes = [Display]
x11.XQueryTree.argtypes = [
    Display,
    Window,
    ctypes.POINTER(Window),
    ctypes.POINTER(Window),
    ctypes.POINTER(ctypes.POINTER(Window)),
    ctypes.POINTER(ctypes.c_uint),
]
x11.XFetchName.argtypes = [Display, Window, ctypes.POINTER(ctypes.POINTER(ctypes.c_char))]
x11.XRaiseWindow.argtypes = [Display, Window]
x11.XSetInputFocus.argtypes = [Display, Window, ctypes.c_int, ctypes.c_ulong]
x11.XSync.argtypes = [Display, ctypes.c_int]
x11.XFlush.argtypes = [Display]
x11.XKeysymToKeycode.restype = ctypes.c_ubyte
x11.XKeysymToKeycode.argtypes = [Display, ctypes.c_ulong]
xtst.XTestFakeKeyEvent.argtypes = [Display, ctypes.c_uint, ctypes.c_int, ctypes.c_ulong]

REVERT_TO_PARENT = 2
CURRENT_TIME = 0
XK_CONTROL_L = 0xFFE3
XK_O = 0x006F


def children(display, window):
    root, parent = Window(), Window()
    kids = ctypes.POINTER(Window)()
    count = ctypes.c_uint()
    ok = x11.XQueryTree(
        display, window, ctypes.byref(root), ctypes.byref(parent), ctypes.byref(kids), ctypes.byref(count)
    )
    if not ok or not kids:
        return []
    return [kids[i] for i in range(count.value)]


def name(display, window):
    text = ctypes.POINTER(ctypes.c_char)()
    if x11.XFetchName(display, window, ctypes.byref(text)) and text:
        return ctypes.string_at(text)
    return None


def find(display, title):
    queue = [x11.XDefaultRootWindow(display)]
    while queue:
        window = queue.pop(0)
        if name(display, window) == title:
            return window
        queue.extend(children(display, window))
    return None


def main():
    display = x11.XOpenDisplay(None)
    if not display:
        print("R-064 sendkeys: cannot open the X display", file=sys.stderr)
        return 1

    deadline = time.time() + 20
    window = None
    while window is None and time.time() < deadline:
        window = find(display, TITLE)
        if window is None:
            time.sleep(0.2)

    if window is None:
        print("R-064 sendkeys: no window titled %r" % TITLE.decode(), file=sys.stderr)
        return 1

    x11.XRaiseWindow(display, window)
    x11.XSetInputFocus(display, window, REVERT_TO_PARENT, CURRENT_TIME)
    x11.XSync(display, 0)
    time.sleep(0.5)

    ctrl = x11.XKeysymToKeycode(display, XK_CONTROL_L)
    key_o = x11.XKeysymToKeycode(display, XK_O)
    for keycode, down in [(ctrl, 1), (key_o, 1), (key_o, 0), (ctrl, 0)]:
        xtst.XTestFakeKeyEvent(display, keycode, down, 0)
        x11.XFlush(display)
        time.sleep(0.05)

    x11.XSync(display, 0)
    print("R-064 sendkeys: pressed Ctrl+O in window 0x%x" % window)
    return 0


if __name__ == "__main__":
    sys.exit(main())
