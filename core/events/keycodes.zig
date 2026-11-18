/// Windows virtual-key codes (the VK_* constants from winuser.h), as sent in the
/// wParam of WM_KEYDOWN / WM_KEYUP / WM_SYSKEYDOWN / WM_SYSKEYUP.
/// Names are readable versions of the VK_* ones; the original name is in the comment
/// where it differs. Letters and digits use their uppercase ASCII value.
pub const KeyCode = enum(usize) {
    // Mouse buttons (only seen through GetKeyState/GetAsyncKeyState, not WM_KEYDOWN)
    MOUSE_LEFT = 0x01, // VK_LBUTTON
    MOUSE_RIGHT = 0x02, // VK_RBUTTON
    CANCEL = 0x03, // VK_CANCEL (Ctrl+Break)
    MOUSE_MIDDLE = 0x04, // VK_MBUTTON
    MOUSE_X1 = 0x05, // VK_XBUTTON1
    MOUSE_X2 = 0x06, // VK_XBUTTON2

    // Editing / control
    BACKSPACE = 0x08, // VK_BACK
    TAB = 0x09,
    CLEAR = 0x0C,
    ENTER = 0x0D, // VK_RETURN (also numpad Enter, flagged as an extended key)
    SHIFT = 0x10, // either side; see LEFT_SHIFT / RIGHT_SHIFT
    CONTROL = 0x11, // either side; see LEFT_CONTROL / RIGHT_CONTROL
    ALT = 0x12, // VK_MENU, either side; arrives as WM_SYSKEYDOWN
    PAUSE = 0x13,
    CAPS_LOCK = 0x14, // VK_CAPITAL

    // IME
    KANA = 0x15, // also VK_HANGUL
    IME_ON = 0x16,
    JUNJA = 0x17,
    FINAL = 0x18,
    KANJI = 0x19, // also VK_HANJA
    IME_OFF = 0x1A,
    ESCAPE = 0x1B,
    CONVERT = 0x1C,
    NON_CONVERT = 0x1D, // VK_NONCONVERT
    ACCEPT = 0x1E,
    MODE_CHANGE = 0x1F, // VK_MODECHANGE

    // Navigation
    SPACE = 0x20,
    PAGE_UP = 0x21, // VK_PRIOR
    PAGE_DOWN = 0x22, // VK_NEXT
    END = 0x23,
    HOME = 0x24,
    LEFT = 0x25,
    UP = 0x26,
    RIGHT = 0x27,
    DOWN = 0x28,
    SELECT = 0x29,
    PRINT = 0x2A,
    EXECUTE = 0x2B,
    PRINT_SCREEN = 0x2C, // VK_SNAPSHOT (only arrives as WM_KEYUP)
    INSERT = 0x2D,
    DELETE = 0x2E,
    HELP = 0x2F,

    // Top-row digits: ASCII '0'..'9'
    KEY_0 = 0x30,
    KEY_1 = 0x31,
    KEY_2 = 0x32,
    KEY_3 = 0x33,
    KEY_4 = 0x34,
    KEY_5 = 0x35,
    KEY_6 = 0x36,
    KEY_7 = 0x37,
    KEY_8 = 0x38,
    KEY_9 = 0x39,

    // Letters: ASCII 'A'..'Z' (always uppercase, whatever Shift/Caps Lock say)
    A = 0x41,
    B = 0x42,
    C = 0x43,
    D = 0x44,
    E = 0x45,
    F = 0x46,
    G = 0x47,
    H = 0x48,
    I = 0x49,
    J = 0x4A,
    K = 0x4B,
    L = 0x4C,
    M = 0x4D,
    N = 0x4E,
    O = 0x4F,
    P = 0x50,
    Q = 0x51,
    R = 0x52,
    S = 0x53,
    T = 0x54,
    U = 0x55,
    V = 0x56,
    W = 0x57,
    X = 0x58,
    Y = 0x59,
    Z = 0x5A,

    LEFT_WIN = 0x5B, // VK_LWIN
    RIGHT_WIN = 0x5C, // VK_RWIN
    APPS = 0x5D, // context-menu key
    SLEEP = 0x5F,

    // Numpad (with Num Lock on; with it off these arrive as the navigation keys)
    NUMPAD_0 = 0x60,
    NUMPAD_1 = 0x61,
    NUMPAD_2 = 0x62,
    NUMPAD_3 = 0x63,
    NUMPAD_4 = 0x64,
    NUMPAD_5 = 0x65,
    NUMPAD_6 = 0x66,
    NUMPAD_7 = 0x67,
    NUMPAD_8 = 0x68,
    NUMPAD_9 = 0x69,
    NUMPAD_MULTIPLY = 0x6A, // VK_MULTIPLY
    NUMPAD_ADD = 0x6B, // VK_ADD
    NUMPAD_SEPARATOR = 0x6C, // VK_SEPARATOR
    NUMPAD_SUBTRACT = 0x6D, // VK_SUBTRACT
    NUMPAD_DECIMAL = 0x6E, // VK_DECIMAL
    NUMPAD_DIVIDE = 0x6F, // VK_DIVIDE

    // Function keys (F10 arrives as WM_SYSKEYDOWN)
    F1 = 0x70,
    F2 = 0x71,
    F3 = 0x72,
    F4 = 0x73,
    F5 = 0x74,
    F6 = 0x75,
    F7 = 0x76,
    F8 = 0x77,
    F9 = 0x78,
    F10 = 0x79,
    F11 = 0x7A,
    F12 = 0x7B,
    F13 = 0x7C,
    F14 = 0x7D,
    F15 = 0x7E,
    F16 = 0x7F,
    F17 = 0x80,
    F18 = 0x81,
    F19 = 0x82,
    F20 = 0x83,
    F21 = 0x84,
    F22 = 0x85,
    F23 = 0x86,
    F24 = 0x87,

    NUM_LOCK = 0x90, // VK_NUMLOCK
    SCROLL_LOCK = 0x91, // VK_SCROLL

    // Left/right modifiers (only from GetKeyState/GetAsyncKeyState; WM_KEYDOWN
    // sends SHIFT/CONTROL/ALT and tells sides apart through the lParam bits)
    LEFT_SHIFT = 0xA0, // VK_LSHIFT
    RIGHT_SHIFT = 0xA1, // VK_RSHIFT
    LEFT_CONTROL = 0xA2, // VK_LCONTROL
    RIGHT_CONTROL = 0xA3, // VK_RCONTROL
    LEFT_ALT = 0xA4, // VK_LMENU
    RIGHT_ALT = 0xA5, // VK_RMENU

    // Browser / media keys
    BROWSER_BACK = 0xA6,
    BROWSER_FORWARD = 0xA7,
    BROWSER_REFRESH = 0xA8,
    BROWSER_STOP = 0xA9,
    BROWSER_SEARCH = 0xAA,
    BROWSER_FAVORITES = 0xAB,
    BROWSER_HOME = 0xAC,
    VOLUME_MUTE = 0xAD,
    VOLUME_DOWN = 0xAE,
    VOLUME_UP = 0xAF,
    MEDIA_NEXT_TRACK = 0xB0,
    MEDIA_PREV_TRACK = 0xB1,
    MEDIA_STOP = 0xB2,
    MEDIA_PLAY_PAUSE = 0xB3,
    LAUNCH_MAIL = 0xB4,
    LAUNCH_MEDIA_SELECT = 0xB5,
    LAUNCH_APP1 = 0xB6,
    LAUNCH_APP2 = 0xB7,

    // Punctuation (VK_OEM_*). The characters are for a US layout; other layouts
    // put different characters on the same keys.
    SEMICOLON = 0xBA, // VK_OEM_1      ; :
    EQUALS = 0xBB, // VK_OEM_PLUS   = +
    COMMA = 0xBC, // VK_OEM_COMMA  , <
    MINUS = 0xBD, // VK_OEM_MINUS  - _
    PERIOD = 0xBE, // VK_OEM_PERIOD . >
    SLASH = 0xBF, // VK_OEM_2      / ?
    GRAVE = 0xC0, // VK_OEM_3      ` ~
    LEFT_BRACKET = 0xDB, // VK_OEM_4      [ {
    BACKSLASH = 0xDC, // VK_OEM_5      \ |
    RIGHT_BRACKET = 0xDD, // VK_OEM_6      ] }
    APOSTROPHE = 0xDE, // VK_OEM_7      ' "
    OEM_8 = 0xDF,
    OEM_102 = 0xE2, // extra key next to left Shift on ISO keyboards (< >)

    PROCESS_KEY = 0xE5, // VK_PROCESSKEY (IME is handling the key)
    PACKET = 0xE7,
    ATTN = 0xF6,
    CRSEL = 0xF7,
    EXSEL = 0xF8,
    EREOF = 0xF9,
    PLAY = 0xFA,
    ZOOM = 0xFB,
    NONAME = 0xFC,
    PA1 = 0xFD,
    OEM_CLEAR = 0xFE,

    _, // non-exhaustive: reserved/unassigned and gamepad codes (0xC3-0xDA) are still valid

    /// The key from a WM_KEYDOWN / WM_KEYUP wParam.
    pub fn fromWParam(wParam: usize) KeyCode {
        return @fromBackingInt(@as(u8, @truncate(wParam)));
    }
};
