(function () {
    const getSupported = () => {
        const menuButtons = Array.from(document.querySelectorAll(".language-menu [data-language]"))
            .map(item => item.dataset.language)
            .filter(Boolean);
        return menuButtons.length ? menuButtons : ["zh", "en"];
    };
    const parameter = "ps4html-language";
    const pageDefault = document.documentElement.dataset.defaultLanguage;
    const getFallback = () => {
        const supported = getSupported();
        return supported.includes(pageDefault) ? pageDefault : (supported.includes("en") ? "en" : supported[0]);
    };
    const currentLanguage = () => {
        const supported = getSupported();
        const value = new URL(window.location.href).searchParams.get(parameter);
        return supported.includes(value) ? value : getFallback();
    };

    function setLanguage(language, writeUrl = true) {
        const supported = getSupported();
        const fallback = getFallback();
        if (!supported.includes(language)) return;
        if (writeUrl) {
            const url = new URL(window.location.href);
            if (language === fallback) url.searchParams.delete(parameter);
            else url.searchParams.set(parameter, language);
            window.history.replaceState(window.history.state, "", url);
        }
        document.documentElement.dataset.language = language;
        document.querySelectorAll("[data-language-panel]").forEach(panel => {
            if (panel.classList.contains("theorem-dependency-navigation")) return;
            panel.hidden = panel.dataset.languagePanel !== language;
        });
        document.documentElement.lang = language === "zh" ? "zh-CN" : language;
        document.querySelectorAll(".language-current").forEach(current => {
            current.textContent = language === "zh" ? "中文" : language.toUpperCase();
        });
        document.querySelectorAll("[data-display-option-text]").forEach(label => {
            label.textContent = language === "zh" ? label.dataset.labelZh : label.dataset.labelEn;
        });
        document.querySelectorAll(".language-menu [data-language]").forEach(item => {
            item.setAttribute("aria-checked", item.dataset.language === language ? "true" : "false");
        });
        let hash;
        try { hash = decodeURIComponent(window.location.hash.slice(1)); }
        catch (_) { hash = ""; }
        if (hash.startsWith("theorem-") || hash.startsWith("definition-")) {
            let base = hash;
            for (const lang of supported) {
                if (lang !== "zh" && hash.endsWith(`-${lang}`)) {
                    base = hash.slice(0, -(lang.length + 1));
                    break;
                }
            }
            const candidate = language === "zh" ? base : `${base}-${language}`;
            const anchor = document.getElementById(candidate) ? candidate : base;
            if (anchor !== hash && document.getElementById(anchor)) {
                const url = new URL(window.location.href);
                url.hash = anchor;
                window.history.replaceState(window.history.state, "", url);
            }
        }
        window.PS4HTMLNavigationState?.carryToLinks();
        document.dispatchEvent(new CustomEvent("ps4html:languagechange", {detail: {language}}));
        document.dispatchEvent(new Event("ps4html:layoutchange"));
    }

    function closeMenus() {
        document.querySelectorAll(".language-switcher.is-open").forEach(switcher => {
            switcher.classList.remove("is-open");
            switcher.classList.add("is-dismissed");
            switcher.querySelector(".language-button")?.setAttribute("aria-expanded", "false");
        });
    }

    document.addEventListener("pointerleave", event => {
        if (event.target.matches?.(".language-switcher")) event.target.classList.remove("is-dismissed");
    }, true);

    document.addEventListener("click", event => {
        const button = event.target.closest(".language-button");
        const item = event.target.closest(".language-menu [data-language]");
        if (item) {
            setLanguage(item.dataset.language);
            closeMenus();
            return;
        }
        if (button) {
            document.querySelectorAll(".display-options.is-open").forEach(menu => {
                menu.classList.remove("is-open");
                menu.classList.add("is-dismissed");
                menu.querySelector(".display-options-button")?.setAttribute("aria-expanded", "false");
            });
            const switcher = button.closest(".language-switcher");
            const open = switcher.classList.toggle("is-open");
            switcher.classList.toggle("is-dismissed", !open);
            button.setAttribute("aria-expanded", open ? "true" : "false");
            return;
        }
        if (!event.target.closest(".language-switcher")) closeMenus();
    });

    document.addEventListener("keydown", event => {
        if (event.key === "Escape") closeMenus();
    });

    window.addEventListener("DOMContentLoaded", () => setLanguage(currentLanguage(), false));
    window.addEventListener("popstate", () => setLanguage(currentLanguage(), false));
})();
