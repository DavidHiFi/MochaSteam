local ffi = require('ffi')
local bit = require('bit')
local millennium = require('millennium')
local logger = require('logger')
ffi.cdef[[
void* FindWindowA(const char*, const char*);
unsigned long GetWindowThreadProcessId(void*, unsigned long*);
void* OpenProcess(unsigned long, int, unsigned long);
int QueryFullProcessImageNameA(void*, unsigned long, char*, unsigned long*);
int CloseHandle(void*);
typedef struct { int state; int flags; unsigned long color; int animation; } MochaAccent;
typedef struct { int attribute; void* data; size_t size; } MochaComposition;
int SetWindowCompositionAttribute(void*, MochaComposition*);
long DwmSetWindowAttribute(void*, unsigned long, const void*, unsigned long);
void* FindWindowExA(void*, void*, const char*, const char*);
typedef struct { int left; int right; int top; int bottom; } MochaMargins;
long DwmExtendFrameIntoClientArea(void*, const MochaMargins*);
typedef struct { long left; long top; long right; long bottom; } MochaRect;
int GetWindowRect(void*, MochaRect*);
int GetWindowTextLengthA(void*);
int IsIconic(void*);
void* GetForegroundWindow(void);
typedef struct { unsigned long size; unsigned long flags; void* active; void* focus; void* capture; void* menu; void* movesize; void* caret; MochaRect caret_rect; } MochaGuiThread;
int GetGUIThreadInfo(unsigned long, MochaGuiThread*);
void* LoadImageA(void*, const char*, unsigned int, int, int, unsigned int);
long SendMessageTimeoutA(void*, unsigned int, unsigned long, long, unsigned int, unsigned int, unsigned long*);
]]
local user32 = ffi.load('user32')
local kernel32 = ffi.load('kernel32')
local dwmapi = ffi.load('dwmapi')

-- Steam names each toast window notificationtoasts_<notificationID>_desktop, so the
-- frontend passes the real name. Only that window family is accepted.
function apply_notification_material(name)
    name = type(name) == 'string' and name or 'notificationtoasts_undefined_desktop'
    if not name:match('^notificationtoasts_[%w%-]+_desktop$') then return false end
    local hwnd = user32.FindWindowA(nil, name)
    if hwnd == nil then return false end
    local pid = ffi.new('unsigned long[1]')
    user32.GetWindowThreadProcessId(hwnd, pid)
    local process = kernel32.OpenProcess(0x1000, 0, pid[0])
    if process == nil then return false end
    local path = ffi.new('char[32768]')
    local size = ffi.new('unsigned long[1]', 32768)
    local queried = kernel32.QueryFullProcessImageNameA(process, 0, path, size)
    kernel32.CloseHandle(process)
    if queried == 0 or not ffi.string(path):lower():match('\\steamwebhelper%.exe$') then return false end
    -- Mocha base #1E1E2E at 68% (rice toast recipe). 85% read as flat colour.
    local accent = ffi.new('MochaAccent[1]', {{4, 0x20, 0xAD2E1E1E, 0}})
    local composition = ffi.new('MochaComposition', {19, accent, ffi.sizeof(accent[0])})
    local applied = user32.SetWindowCompositionAttribute(hwnd, composition) ~= 0
    if applied then
        local corner = ffi.new('int[1]', 2)
        local border = ffi.new('unsigned long[1]', 0xFFFFFFFE)
        dwmapi.DwmSetWindowAttribute(hwnd, 33, corner, 4)
        dwmapi.DwmSetWindowAttribute(hwnd, 34, border, 4)
        logger:info('Applied native acrylic to Steam desktop notification')
    end
    return applied
end

local function is_steam_helper(hwnd)
    local pid = ffi.new('unsigned long[1]')
    user32.GetWindowThreadProcessId(hwnd, pid)
    local process = kernel32.OpenProcess(0x1000, 0, pid[0])
    if process == nil then return false end
    local path = ffi.new('char[32768]')
    local size = ffi.new('unsigned long[1]', 32768)
    local queried = kernel32.QueryFullProcessImageNameA(process, 0, path, size)
    kernel32.CloseHandle(process)
    return queried ~= 0 and ffi.string(path):lower():match('\\steamwebhelper%.exe$') ~= nil
end

-- Pop-up menus are their own windows, so CSS blur inside them only sees the menu
-- itself. Windows acrylic on the window frosts whatever is behind it: the Steam
-- page or the desktop. Tint: Mocha base #1E1E2E at 85%, the same recipe as the desktop
-- menus (seamless-flyouts). 60% mantle let colour shapes read through (owner, 2026-11-23).
local MENU_TINT = 0xD82E1E1E
local function frost_menu(hwnd)
    local accent = ffi.new('MochaAccent[1]', {{4, 0x20, MENU_TINT, 0}})
    local composition = ffi.new('MochaComposition', {19, accent, ffi.sizeof(accent[0])})
    if user32.SetWindowCompositionAttribute(hwnd, composition) == 0 then return false end
    local corner = ffi.new('int[1]', 2)
    local border = ffi.new('unsigned long[1]', 0xFFFFFFFE)
    dwmapi.DwmSetWindowAttribute(hwnd, 33, corner, 4)
    dwmapi.DwmSetWindowAttribute(hwnd, 34, border, 4)
    return true
end
function apply_menu_material(title)
    if type(title) ~= 'string' then return false end
    if not (title == 'Menu' or title:match('^[%w ]+ Menu$') or title:match('^[%w ]+ Supernav$')) then
        return false
    end
    local applied = false
    local hwnd = user32.FindWindowExA(nil, nil, nil, title)
    while hwnd ~= nil do
        if is_steam_helper(hwnd) and frost_menu(hwnd) then applied = true end
        hwnd = user32.FindWindowExA(nil, hwnd, nil, title)
    end
    return applied
end

-- The menu bar menus (Steam, View, Friends...) have no window title, so the
-- frontend passes the menu's screen box as "x,y,width,height" instead. Only an
-- untitled Steam pop-up window at exactly that box is frosted.
function apply_menu_material_at(rect)
    if type(rect) ~= 'string' then return false end
    local x, y, w, h = rect:match('^(%-?%d+),(%-?%d+),(%d+),(%d+)$')
    if not x then return false end
    x, y, w, h = tonumber(x), tonumber(y), tonumber(w), tonumber(h)
    if w < 8 or h < 8 then return false end
    local applied = false
    local box = ffi.new('MochaRect')
    local hwnd = user32.FindWindowExA(nil, nil, 'SDL_app', nil)
    while hwnd ~= nil do
        if user32.GetWindowTextLengthA(hwnd) == 0 and user32.GetWindowRect(hwnd, box) ~= 0
            and box.left == x and box.top == y and box.right - box.left == w and box.bottom - box.top == h
            and is_steam_helper(hwnd) and frost_menu(hwnd) then
            applied = true
        end
        hwnd = user32.FindWindowExA(nil, hwnd, 'SDL_app', nil)
    end
    return applied
end

-- Steam's window has a Windows title bar on top of its own page. The house glass sheet
-- (rice style.md) covers both as one dark frosted sheet, in front and behind: no system
-- backdrop (type 3 turned the whole window flat light grey), blur-behind on the whole
-- window, acrylic accent with the Mocha tint, frame stretched under the page, which the
-- theme leaves clear once this returns 'glass' (html.mocha-main-glass, dwmx.css).
-- Settings live in %LOCALAPPDATA%\MochaSteam\settings.ini (written with defaults).
-- The frontend calls this after every focus change.
local SETTINGS_DEFAULTS = {
    main_glass = 'on',        -- on: dark frosted glass. off: solid main_solid colour
    main_tint = '8C1B1111',   -- house glass tint, AABBGGRR: 8C = 55% of Mocha crust #11111B
    main_solid = '2E1E1E',    -- solid colour, BBGGRR (#1E1E2E)
}
local SETTINGS_TEXT = [[
; MochaSteam: Steam main window look. Restart Steam or switch windows to apply.
; Delete a line (or this file) to get its default back.
; main_glass: on = dark frosted glass over title bar and page, off = solid colour
main_glass=on
; main_tint: glass tint as AABBGGRR hex. Default 8C1B1111 (crust #11111B at 55%)
main_tint=8C1B1111
; main_solid: colour when main_glass is off, BBGGRR hex
main_solid=2E1E1E
]]
local function read_settings()
    local s = {}
    for k, v in pairs(SETTINGS_DEFAULTS) do s[k] = v end
    local path = (os.getenv('LOCALAPPDATA') or '') .. '\\MochaSteam\\settings.ini'
    local f = io.open(path, 'r')
    if not f then
        pcall(ffi.cdef, 'int CreateDirectoryA(const char*, void*);')
        kernel32.CreateDirectoryA((os.getenv('LOCALAPPDATA') or '') .. '\\MochaSteam', nil)
        local out = io.open(path, 'w')
        if out then out:write(SETTINGS_TEXT); out:close() end
        return s
    end
    for line in f:lines() do
        local k, v = line:match('^%s*([%w_]+)%s*=%s*([%w]+)%s*$')
        if k and SETTINGS_DEFAULTS[k] then s[k] = v end
    end
    f:close()
    return s
end
local function hex(v, fallback) return tonumber(v or '', 16) or tonumber(fallback, 16) end
-- Seamless Controls runs inside steam.exe and rewrites every backdrop request from this
-- process to its own blur-behind (backdrop 0), which frosted the caption over the solid
-- page. A private copy of dwmapi.dll is not hooked, so the main window's calls go there.
local function load_direct_dwm()
    local dir = (os.getenv('LOCALAPPDATA') or '') .. '\\MochaSteam'
    local copy = dir .. '\\dwmapi-direct.dll'
    local ok, lib = pcall(function()
        local src = assert(io.open((os.getenv('SystemRoot') or 'C:\\Windows') .. '\\System32\\dwmapi.dll', 'rb'))
        local bytes = src:read('*a'); src:close()
        local have = io.open(copy, 'rb')
        local same = have and have:read('*a') == bytes
        if have then have:close() end
        if not same then
            pcall(ffi.cdef, 'int CreateDirectoryA(const char*, void*);')
            kernel32.CreateDirectoryA(dir, nil)
            local out = assert(io.open(copy, 'wb')); out:write(bytes); out:close()
        end
        return ffi.load(copy)
    end)
    if ok then return lib end
    logger:info('Private dwmapi copy unavailable, using the shared one: ' .. tostring(lib))
    return dwmapi
end
local dwm_direct = load_direct_dwm()
-- The title bar pill reads ICON_SMALL2 first; the icon swap mod only replaces ICON_BIG
-- and ICON_SMALL, so the pill kept the stock Steam logo. Put the Mocha Steam icon on
-- all three slots here (the same .ico the icon mod wrote), once per window apply.
local steam_icon_small, steam_icon_big, steam_icon_tried = nil, nil, false
local function apply_steam_icon(hwnd)
    if not steam_icon_tried then
        steam_icon_tried = true
        local path = (os.getenv('LOCALAPPDATA') or '') .. '\\Mocha Steam\\Steam-Mocha.ico'
        local f = io.open(path, 'rb')
        if f then
            f:close()
            steam_icon_small = user32.LoadImageA(nil, path, 1, 16, 16, 0x10) -- LR_LOADFROMFILE
            steam_icon_big = user32.LoadImageA(nil, path, 1, 32, 32, 0x10)
        end
    end
    if steam_icon_small == nil and steam_icon_big == nil then return end
    local result = ffi.new('unsigned long[1]')
    local function set_icon(kind, icon)
        if icon ~= nil and icon ~= 0 then
            user32.SendMessageTimeoutA(hwnd, 0x80, kind, ffi.cast('long', icon), 0x2, 2000, result) -- WM_SETICON, SMTO_ABORTIFHUNG
        end
    end
    set_icon(2, steam_icon_big or steam_icon_small) -- ICON_SMALL2: the pill reads this first
    set_icon(0, steam_icon_small or steam_icon_big) -- ICON_SMALL
    set_icon(1, steam_icon_big or steam_icon_small) -- ICON_BIG
end
function apply_main_window_material(force_reset)
    local hwnd = user32.FindWindowA('SDL_app', 'Steam')
    if hwnd == nil or not is_steam_helper(hwnd) then return false end
    local s = read_settings()
    local glass = s.main_glass ~= 'off'
    local reset = force_reset == true or force_reset == 'true' or force_reset == 1
    local function accent(state, colour)
        local a = ffi.new('MochaAccent[1]', {{state, state == 0 and 0 or 2, colour, 0}})
        return user32.SetWindowCompositionAttribute(hwnd, ffi.new('MochaComposition', {19, a, ffi.sizeof(a[0])})) ~= 0
    end
    local function attr(id, value)
        return dwm_direct.DwmSetWindowAttribute(hwnd, id, ffi.new('unsigned long[1]', value), 4) == 0
    end
    -- No GDI FillRect wipe: painting the client black (pass 24) coincided with the
    -- window going pitch black during drags, so the black fill is gone for good.
    local ok = attr(38, 1) -- no system backdrop: type 3 and 4 draw flat grey here
    ok = attr(20, 1) and ok -- dark title bar
    ok = attr(33, 2) and ok -- rounded corners
    ok = attr(34, 0xFFFFFFFE) and ok -- no DWM client-edge border line
    -- Only toggle accent off-then-on and clear the parent client DC on initial load or
    -- restore from tray. Doing it on focus or drag flickers and can leave the window black.
    if reset then
        accent(0, 0)
        -- No DwmEnableBlurBehindWindow here any more: the accent acrylic already
        -- blurs, and the extra whole-window blur passes smeared drags (pass 28).
    end
    pcall(apply_steam_icon, hwnd)
    if glass then
        local tint = hex(s.main_tint, SETTINGS_DEFAULTS.main_tint)
        ok = accent(4, tint) and ok
        -- The page content lives in the CEF child window, not the SDL parent, and
        -- DWM's drag snapshot only carries the surfaces with their own backdrops.
        -- Parent-only glass left the drag snapshot a flat matte (black with the old
        -- GDI fill, pale without it). Give the child its own backdrop too: blur
        -- behind plus a light crust tint (25% alpha, same colour, so the page does
        -- not double-darken under the parent tint). Reset only, like the parent blur.
        if reset then
            local cef = user32.FindWindowExA(hwnd, nil, 'CefBrowserWindow', nil)
            if cef ~= nil then
                local child_tint = (tint % 0x1000000) + 0x40000000
                local ca = ffi.new('MochaAccent[1]', {{4, 2, child_tint, 0}})
                user32.SetWindowCompositionAttribute(cef, ffi.new('MochaComposition', {19, ca, ffi.sizeof(ca[0])}))
                -- Accent only on the child too: its blur-behind pass doubled the
                -- per-frame blur cost during drags and smeared the moving window.
                dwm_direct.DwmSetWindowAttribute(cef, 38, ffi.new('unsigned long[1]', 1), 4)
            end
        end
        ok = dwm_direct.DwmExtendFrameIntoClientArea(hwnd, ffi.new('MochaMargins', {-1, -1, -1, -1})) == 0 and ok
        -- Transparent caption colour (DWMWA_COLOR_NONE) so the native title bar and
        -- the clear page share one unbroken sheet of dark frosted glass.
        ok = attr(35, 0xFFFFFFFE) and ok
        return ok and 'glass' or false
    end
    ok = dwm_direct.DwmExtendFrameIntoClientArea(hwnd, ffi.new('MochaMargins', {0, 0, 0, 0})) == 0 and ok
    ok = attr(35, hex(s.main_solid, SETTINGS_DEFAULTS.main_solid)) and ok
    return ok and 'solid' or false
end

-- The main page never reports DOM focus (document.hasFocus stays false even in
-- front), so the frontend asks the backend which window is in front instead.
function is_main_window_active()
    local hwnd = user32.FindWindowA('SDL_app', 'Steam')
    if hwnd == nil or not is_steam_helper(hwnd) then return false end
    return user32.GetForegroundWindow() == hwnd
end

-- True while Windows is moving or resizing this window by hand. GetCapture only sees the
-- calling thread's own windows, so from steam.exe it was always empty for this window
-- (it belongs to steamwebhelper.exe); the window's own thread has to be asked instead.
local function is_moving(hwnd)
    local info = ffi.new('MochaGuiThread')
    info.size = ffi.sizeof(info)
    if user32.GetGUIThreadInfo(user32.GetWindowThreadProcessId(hwnd, nil), info) == 0 then return false end
    return bit.band(info.flags, 0x2) ~= 0 and info.movesize == hwnd -- GUI_INMOVESIZE
end

-- Focus, position and iconic state in one string, so the frontend can reassert
-- the glass after any of them changes (the T3 keepMaterial pattern): other mods
-- can leave the backdrop stale across focus, move and cloak cycles.
function main_window_state()
    local hwnd = user32.FindWindowA('SDL_app', 'Steam')
    if hwnd == nil or not is_steam_helper(hwnd) then return '0:0,0,0,0:1:0' end
    local active = user32.GetForegroundWindow() == hwnd and 1 or 0
    local rect = ffi.new('MochaRect[1]')
    local rs = '0,0,0,0'
    if user32.GetWindowRect(hwnd, rect) ~= 0 then
        rs = string.format('%d,%d,%d,%d', rect[0].left, rect[0].top, rect[0].right, rect[0].bottom)
    end
    local iconic = user32.IsIconic(hwnd) ~= 0 and 1 or 0
    -- The frontend holds its reassert calls off while the window is being dragged.
    return string.format('%d:%s:%d:%d', active, rs, iconic, is_moving(hwnd) and 1 or 0)
end

-- Small windows (game properties, settings, dialogs) get the same glass caption as the
-- main window. The frontend passes the window's own title; only Steam windows with
-- exactly that title are touched.
function apply_window_material(title)
    if type(title) ~= 'string' or title == '' or #title > 260 or title == 'Steam' then return false end
    local margins = ffi.new('MochaMargins', {-1, -1, -1, -1})
    local none = ffi.new('unsigned long[1]', 0xFFFFFFFE)
    local applied = false
    local hwnd = user32.FindWindowExA(nil, nil, 'SDL_app', title)
    while hwnd ~= nil do
        if is_steam_helper(hwnd)
            and dwmapi.DwmExtendFrameIntoClientArea(hwnd, margins) == 0
            and dwmapi.DwmSetWindowAttribute(hwnd, 35, none, 4) == 0 then
            applied = true
        end
        hwnd = user32.FindWindowExA(nil, hwnd, 'SDL_app', title)
    end
    return applied
end

return {
    on_load = function() millennium.ready() end,
    on_frontend_loaded = function() end,
    on_unload = function() end,
}
