// Popup menus: Steam sizes a popup window from the stock layout before the theme's
// menu styles finish loading, then never measures again, so a themed menu (more
// padding, 2px edges) gets its bottom cut off. Grow the window to fit the menu.
//
// Pass 3: the store hover menu (Supernav) sometimes stayed on screen after the
// pointer left. The old version resized on every layout change, including while
// Steam was hiding the window, and a resize at that moment can bring the window
// back. Now it grows the window at most once per showing, only while the menu is
// really on screen, and never once Steam has started to hide it.
(() => {
    if (!/(Menu|Supernav)$/.test(document.title)) return;
    const W = window.SteamClient && SteamClient.Window;
    if (!W || typeof W.ResizeTo !== "function") return;

    let watched = null;
    let grown = false;
    let pending = 0;
    const shown = () => document.visibilityState === "visible" && innerHeight > 0 && innerWidth > 0;

    const fit = () => {
        pending = 0;
        if (grown || !shown()) return;
        const m = document.querySelector(".contextMenu");
        if (!m || !m.isConnected) return;
        const w = Math.ceil(m.offsetWidth), h = Math.ceil(m.offsetHeight);
        if (!w || !h) return;
        if (h > innerHeight + 0.5 || w > innerWidth + 0.5) {
            grown = true;
            W.ResizeTo(Math.max(innerWidth, w), Math.max(innerHeight, h), true);
        }
    };
    // wait two frames so a hide that is already under way wins
    const queueFit = () => {
        if (pending || grown) return;
        pending = requestAnimationFrame(() => { pending = requestAnimationFrame(fit); });
    };

    // Menu open animation (a theme setting, off by default): the option sheet keys its
    // keyframes on html.mocha-menu-anim, so drop and re-add the class on every showing.
    const replay = () => {
        const h = document.documentElement;
        h.classList.remove("mocha-menu-anim");
        void h.offsetWidth;
        h.classList.add("mocha-menu-anim");
    };

    const ro = new ResizeObserver(queueFit);
    const watch = () => {
        const m = document.querySelector(".contextMenu");
        if (m !== watched) {
            if (watched) ro.unobserve(watched);
            if (m) ro.observe(m);
            watched = m;
            grown = false;
            if (m && shown()) replay();
        }
        if (m) queueFit();
    };
    new MutationObserver(watch).observe(document.documentElement, { childList: true, subtree: true });
    document.addEventListener("visibilitychange", () => {
        if (document.visibilityState !== "visible") {
            if (pending) cancelAnimationFrame(pending);
            pending = 0;
            grown = false;
            return;
        }
        replay();
        queueFit();
    });
    window.addEventListener("load", watch);
    watch();
    setTimeout(watch, 300);
})();
