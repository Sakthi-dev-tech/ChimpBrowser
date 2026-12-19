// Adds keyboard hints to visible interactive elements for clicking or focusing them.

(() => {
    window.chimpClick?.cancel();

    const alphabet = "asdfghjkl";
    const controller = new AbortController();
    const { signal } = controller;
    let prefix = "";

    const overlay = document.createElement("div");
    overlay.style.cssText =
        "all:initial;position:fixed;inset:0;" +
        "z-index:2147483647;pointer-events:none";

    const shadow = overlay.attachShadow({ mode: "closed" });

    function cancel() {
        controller.abort();
        overlay.remove();
        delete window.chimpClick;
    }

    const selector = [
        "a[href]",
        "button",
        "input:not([type=hidden])",
        "select",
        "textarea",
        "summary",
        "[role=button]",
        "[role=link]",
        "[onclick]",
        "[contenteditable]:not([contenteditable=false])",
        "[tabindex]:not([tabindex='-1'])",
    ].join(",");

    const targets = [];

    for (const element of document.querySelectorAll(selector)) {
        if (element.matches(":disabled, [aria-disabled=true]")) continue;
        if (element.closest("[inert]")) continue;

        const style = getComputedStyle(element);
        if (style.visibility !== "visible" || Number(style.opacity) === 0) {
            continue;
        }

        for (const rect of element.getClientRects()) {
            const left = Math.max(0, rect.left);
            const top = Math.max(0, rect.top);
            const right = Math.min(innerWidth, rect.right);
            const bottom = Math.min(innerHeight, rect.bottom);

            if (right <= left || bottom <= top) continue;

            // shortcut: test the visible center only; sample more points if needed.
            const hit = document.elementFromPoint(
                (left + right) / 2,
                (top + bottom) / 2,
            );

            if (!hit || !element.contains(hit)) continue;

            targets.push({ element, left, top });
            break;
        }
    }

    if (targets.length === 0) return;

    // Every label has the same length: no label prefixes another.
    let length = 1;
    while (alphabet.length ** length < targets.length) length++;

    function labelFor(index) {
        let label = "";

        for (let i = 0; i < length; i++) {
            label = alphabet[index % alphabet.length] + label;
            index = Math.floor(index / alphabet.length);
        }

        return label;
    }

    const hints = targets.map((target, index) => {
        const label = labelFor(index);
        const badge = document.createElement("span");

        badge.textContent = label;
        badge.style.cssText =
            `position:absolute;left:${target.left}px;top:${target.top}px;` +
            "padding:2px 4px;border:1px solid #000;border-radius:3px;" +
            "background:#ffd000;color:#000;font:bold 13px monospace;";

        shadow.append(badge);
        return { ...target, label, badge };
    });

    function render() {
        for (const hint of hints) {
            hint.badge.hidden = !hint.label.startsWith(prefix);
        }
    }

    window.addEventListener(
        "keydown",
        (event) => {
            // Do not let hint keys type into inputs or trigger page shortcuts.
            event.preventDefault();
            event.stopImmediatePropagation();

            if (event.key === "Escape") {
                cancel();
                return;
            }

            if (event.key === "Backspace") {
                prefix = prefix.slice(0, -1);
                render();
                return;
            }

            if (
                event.ctrlKey ||
                event.altKey ||
                event.metaKey ||
                event.repeat
            ) {
                return;
            }

            const key = event.key.toLowerCase();
            if (key.length !== 1 || !alphabet.includes(key)) return;

            const next = prefix + key;
            if (!hints.some((hint) => hint.label.startsWith(next))) return;

            prefix = next;
            const match = hints.find((hint) => hint.label === prefix);

            if (!match) {
                render();
                return;
            }

            cancel();

            if (!match.element.isConnected) return;

            match.element.focus({ preventScroll: true });

            if (!match.element.isContentEditable) {
                match.element.click();
            }

            window.chimpClickEnded();
        },
        { capture: true, signal },
    );

    // Cancel rather than leave labels pointing at old coordinates.
    window.addEventListener("scroll", cancel, {
        capture: true,
        signal,
    });
    window.addEventListener("resize", cancel, { signal });
    window.addEventListener("pagehide", cancel, { signal });

    window.chimpClick = { cancel };
    document.documentElement.append(overlay);
})();
