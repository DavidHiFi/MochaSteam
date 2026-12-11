local ffi = require('ffi')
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
void* GetForegroundWindow(void);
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

-- Steam's window has a Windows title bar on top of its own page. Only Windows' own
-- backdrop covers both as one sheet, so in front the main window takes the system
-- frosted glass (dark), stretched under the whole window, and the theme leaves the page
-- clear. Behind other windows Windows swaps that glass for flat light grey, so there the
-- caption and page are both solid MAIN_REST_COLOUR (dwmx.css matches it).
-- The frontend calls this after every focus change.
local MAIN_BACKDROP = 3 -- DWMWA_SYSTEMBACKDROP_TYPE: 3 = acrylic
local MAIN_REST_COLOUR = 0x002E1E1E -- COLORREF (0x00BBGGRR) for #1E1E2E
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
function apply_main_window_material()
    local hwnd = user32.FindWindowA('SDL_app', 'Steam')
    if hwnd == nil or not is_steam_helper(hwnd) then return false end
    local off = ffi.new('MochaAccent[1]', {{0, 0, 0, 0}})
    user32.SetWindowCompositionAttribute(hwnd, ffi.new('MochaComposition', {19, off, ffi.sizeof(off[0])}))
    local dark = ffi.new('int[1]', 1)
    dwm_direct.DwmSetWindowAttribute(hwnd, 20, dark, 4)
    local front = user32.GetForegroundWindow() == hwnd
    local edge = front and -1 or 0
    local margins = ffi.new('MochaMargins', {edge, edge, edge, edge})
    local backdrop = ffi.new('int[1]', front and MAIN_BACKDROP or 1)
    local caption = ffi.new('unsigned long[1]', front and 0xFFFFFFFE or MAIN_REST_COLOUR)
    local ok = dwm_direct.DwmExtendFrameIntoClientArea(hwnd, margins) == 0
    ok = dwm_direct.DwmSetWindowAttribute(hwnd, 38, backdrop, 4) == 0 and ok
    return dwm_direct.DwmSetWindowAttribute(hwnd, 35, caption, 4) == 0 and ok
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
