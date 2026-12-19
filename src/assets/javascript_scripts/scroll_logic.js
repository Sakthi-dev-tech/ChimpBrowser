// Labels scrollable page regions and exposes selection and smooth-scrolling controls.

(() => {
    const page = document.scrollingElement;
    const allowsScroll = (value) => ["auto", "overlay", "scroll"].includes(value);

    const targets = [...document.querySelectorAll("*")]
        .map((element) => {
            const style = getComputedStyle(element);
            const rect = element.getBoundingClientRect();
            const isPage = element === page;

            const horizontal =
                element.scrollWidth > element.clientWidth &&
                (isPage || allowsScroll(style.overflowX));
            const vertical =
                element.scrollHeight > element.clientHeight &&
                (isPage || allowsScroll(style.overflowY));

            const visible =
                isPage ||
                (rect.width > 0 &&
                    rect.height > 0 &&
                    rect.bottom > 0 &&
                    rect.right > 0 &&
                    rect.top < innerHeight &&
                    rect.left < innerWidth);

            return { element, horizontal, vertical, visible };
        })
        .filter(
            (target) =>
                target.visible && (target.horizontal || target.vertical),
        );

    let selected = null;

    document.getElementById("chimpScrollHints")?.remove();

    const overlay = document.createElement("div");
    overlay.id = "chimpScrollHints";
    overlay.style.cssText =
        "position:fixed;inset:0;z-index:2147483647;pointer-events:none";

    document.documentElement.append(overlay);

    const shadow = overlay.attachShadow({ mode: "closed" });

    targets.forEach((target, index) => {
        const rect =
            target.element === page
                ? { left: 0, top: 0, right: innerWidth, bottom: innerHeight }
                : target.element.getBoundingClientRect();

        // Get coordinates of the target
        const left = Math.max(0, rect.left);
        const top = Math.max(0, rect.top);
        const right = Math.min(innerWidth, rect.right);
        const bottom = Math.min(innerHeight, rect.bottom);

        if (right <= left || bottom <= top) return;

        const box = document.createElement("div");
        box.style.cssText =
            `position:absolute;left:${left}px;top:${top}px;` +
            `width:${right - left}px;height:${bottom - top}px;` +
            "box-sizing:border-box;border:2px solid #ffdf00;";

        const label = document.createElement("span");
        label.textContent = String(index + 1); // This will make the index 1-indexed
        label.style.cssText =
            "position:absolute;right:0;top:0;padding:4px 8px;" +
            "background:#ffdf00; color:#000;font:bold 14px monospace";

        box.append(label);
        shadow.append(box);
    });

    window.chimpScroll = {
        targets,

        select(index) {
            overlay.remove();

            const target = targets[index - 1]; // Change 1-index back to 0-indexed
            if (!target?.element.isConnected) return false;

            selected = target.element;
            return true;
        },

        cancel() {
            overlay.remove();
        },

        scrollBy(left, top) {
            if (!selected?.isConnected) return;

            selected.scrollBy({
                left,
                top,
                behavior: "smooth",
            });
        },
    };
})();
