#!/usr/bin/env python3
"""R-041: the few X11 actions ci/platform/linux/R-041.sh needs, with XTEST.

A fallback for machines where xdotool is missing and cannot be installed
(no passwordless sudo). It needs only the standard library and
libX11/libXtst, which every X server with GTK has. It never moves or
clicks the pointer.

  R-041-x11.py display                 exit 0 when the X display opens
  R-041-x11.py wait-name TITLE SECONDS print the id of the first window named
                                       exactly TITLE; exit 1 when none appears
  R-041-x11.py focus-name              print the name of the window that holds
                                       the X input focus (or of its nearest
                                       named ancestor); empty when none
  R-041-x11.py key COMBO               press COMBO (e.g. alt+Up) with XTEST;
                                       the keys go to the focused window
  R-041-x11.py screenshot PATH         save the whole screen as a PNG
"""
import ctypes
import ctypes.util
import sys
import time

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
x11.XGetInputFocus.argtypes = [Display, ctypes.POINTER(Window), ctypes.POINTER(ctypes.c_int)]
x11.XSync.argtypes = [Display, ctypes.c_int]
x11.XFlush.argtypes = [Display]
x11.XFree.argtypes = [ctypes.c_void_p]
x11.XKeysymToKeycode.restype = ctypes.c_ubyte
x11.XKeysymToKeycode.argtypes = [Display, ctypes.c_ulong]
x11.XStringToKeysym.restype = ctypes.c_ulong
x11.XStringToKeysym.argtypes = [ctypes.c_char_p]
xtst.XTestFakeKeyEvent.argtypes = [Display, ctypes.c_uint, ctypes.c_int, ctypes.c_ulong]

# A BadWindow from a window that vanished between two calls must not end
# the process (the default Xlib error handler exits).
ERROR_HANDLER = ctypes.CFUNCTYPE(ctypes.c_int, Display, ctypes.c_void_p)(lambda _d, _e: 0)
x11.XSetErrorHandler(ERROR_HANDLER)

MODIFIERS = {"alt": "Alt_L", "ctrl": "Control_L", "shift": "Shift_L", "super": "Super_L"}


def tree(display, window):
    root, parent = Window(), Window()
    kids = ctypes.POINTER(Window)()
    count = ctypes.c_uint()
    ok = x11.XQueryTree(
        display, window, ctypes.byref(root), ctypes.byref(parent), ctypes.byref(kids), ctypes.byref(count)
    )
    if not ok:
        return None, []
    found = [kids[i] for i in range(count.value)] if kids else []
    if kids:
        x11.XFree(kids)
    return parent.value, found


def name(display, window):
    text = ctypes.POINTER(ctypes.c_char)()
    if x11.XFetchName(display, window, ctypes.byref(text)) and text:
        value = ctypes.string_at(text).decode("utf-8", "replace")
        x11.XFree(text)
        return value
    return None


def find(display, title):
    queue = [x11.XDefaultRootWindow(display)]
    while queue:
        window = queue.pop(0)
        if name(display, window) == title:
            return window
        queue.extend(tree(display, window)[1])
    return None


def focus_name(display):
    focus, revert = Window(), ctypes.c_int()
    x11.XGetInputFocus(display, ctypes.byref(focus), ctypes.byref(revert))
    window = focus.value
    root = x11.XDefaultRootWindow(display)
    # 0 is None, 1 is PointerRoot: no window holds the focus itself.
    while window not in (0, 1) and window != root:
        found = name(display, window)
        if found is not None:
            return found
        window, _ = tree(display, window)
        if window is None:
            break
    return ""


def press(display, combo):
    keys = []
    for part in combo.split("+"):
        keysym = x11.XStringToKeysym(MODIFIERS.get(part.lower(), part).encode())
        keycode = x11.XKeysymToKeycode(display, keysym) if keysym else 0
        if not keycode:
            print("R-041 x11: unknown key %r" % part, file=sys.stderr)
            return 1
        keys.append(keycode)
    for keycode in keys:
        xtst.XTestFakeKeyEvent(display, keycode, 1, 0)
        x11.XFlush(display)
        time.sleep(0.03)
    for keycode in reversed(keys):
        xtst.XTestFakeKeyEvent(display, keycode, 0, 0)
        x11.XFlush(display)
        time.sleep(0.03)
    x11.XSync(display, 0)
    return 0


class XImage(ctypes.Structure):
    _fields_ = [
        ("width", ctypes.c_int),
        ("height", ctypes.c_int),
        ("xoffset", ctypes.c_int),
        ("format", ctypes.c_int),
        ("data", ctypes.POINTER(ctypes.c_char)),
        ("byte_order", ctypes.c_int),
        ("bitmap_unit", ctypes.c_int),
        ("bitmap_bit_order", ctypes.c_int),
        ("bitmap_pad", ctypes.c_int),
        ("depth", ctypes.c_int),
        ("bytes_per_line", ctypes.c_int),
        ("bits_per_pixel", ctypes.c_int),
        ("red_mask", ctypes.c_ulong),
        ("green_mask", ctypes.c_ulong),
        ("blue_mask", ctypes.c_ulong),
    ]


x11.XGetImage.restype = ctypes.POINTER(XImage)
x11.XGetImage.argtypes = [
    Display,
    Window,
    ctypes.c_int,
    ctypes.c_int,
    ctypes.c_uint,
    ctypes.c_uint,
    ctypes.c_ulong,
    ctypes.c_int,
]
x11.XDisplayWidth.argtypes = [Display, ctypes.c_int]
x11.XDisplayHeight.argtypes = [Display, ctypes.c_int]
x11.XDefaultScreen.argtypes = [Display]


def screenshot(display, path):
    """Writes the root window as an RGB PNG (32 bits per pixel, TrueColor)."""
    import struct
    import zlib

    screen = x11.XDefaultScreen(display)
    width, height = x11.XDisplayWidth(display, screen), x11.XDisplayHeight(display, screen)
    image = x11.XGetImage(display, x11.XDefaultRootWindow(display), 0, 0, width, height, 0xFFFFFFFF, 2)
    if not image:
        print("R-041 x11: XGetImage failed", file=sys.stderr)
        return 1
    img = image.contents
    if img.bits_per_pixel != 32:
        print("R-041 x11: %d bits per pixel is not supported" % img.bits_per_pixel, file=sys.stderr)
        return 1
    raw = ctypes.string_at(img.data, img.bytes_per_line * img.height)
    shifts = [(mask & -mask).bit_length() - 1 for mask in (img.red_mask, img.green_mask, img.blue_mask)]
    # Byte index of each channel inside a little- or big-endian 32-bit pixel.
    index = [s // 8 if img.byte_order == 0 else 3 - s // 8 for s in shifts]
    rows = bytearray()
    for y in range(img.height):
        line = raw[y * img.bytes_per_line : y * img.bytes_per_line + img.width * 4]
        rgb = bytearray(img.width * 3)
        for channel in range(3):
            rgb[channel::3] = line[index[channel] :: 4]
        rows += b"\x00" + rgb

    def chunk(kind, data):
        body = kind + data
        return struct.pack(">I", len(data)) + body + struct.pack(">I", zlib.crc32(body) & 0xFFFFFFFF)

    header = struct.pack(">IIBBBBB", img.width, img.height, 8, 2, 0, 0, 0)
    with open(path, "wb") as out:
        out.write(b"\x89PNG\r\n\x1a\n")
        out.write(chunk(b"IHDR", header))
        out.write(chunk(b"IDAT", zlib.compress(bytes(rows), 6)))
        out.write(chunk(b"IEND", b""))
    return 0


def main(argv):
    display = x11.XOpenDisplay(None)
    if not display:
        print("R-041 x11: cannot open the X display", file=sys.stderr)
        return 1
    command = argv[1] if len(argv) > 1 else ""
    if command == "display":
        return 0
    if command == "wait-name" and len(argv) == 4:
        deadline = time.time() + float(argv[3])
        while time.time() < deadline:
            window = find(display, argv[2])
            if window is not None:
                print(window)
                return 0
            time.sleep(0.25)
        return 1
    if command == "focus-name":
        print(focus_name(display))
        return 0
    if command == "key" and len(argv) == 3:
        return press(display, argv[2])
    if command == "screenshot" and len(argv) == 3:
        return screenshot(display, argv[2])
    print(__doc__, file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv))
