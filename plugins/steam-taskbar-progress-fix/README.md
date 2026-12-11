# Taskbar Download progress: crash fix

A drop-in `backend/taskbar.lua` for the third-party Millennium plugin
"Taskbar Download progress" (steam-taskbar-progress 2.3.0).

The stock plugin joined COM as a single-threaded apartment. That makes a hidden
window the plugin host never services, so Windows marks the plugin "Not
Responding" and `taskkill /F /FI "status eq NOT RESPONDING"` kills it (exit code
1, Millennium's "Not our finest moment" box). This copy joins the multithreaded
apartment instead, so there is no window to hang. It also drops and rebuilds the
taskbar link when Explorer restarts, and rounds fractional percentages.

Install: copy `taskbar.lua` over
`Steam\millennium\plugins\steam-taskbar-progress\backend\taskbar.lua`, then
restart the plugin. A plugin update overwrites it; copy it again.
