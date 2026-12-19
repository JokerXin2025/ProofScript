(function () {
    const options = {
        wrappers: {
            parameter: "ps-display-wrappers",
            defaultValue: false,
        },
        betaReduce: {
            parameter: "ps-display-beta-reduce",
            defaultValue: false,
        },
        displayStyle: {
            parameter: "ps-display-display-style",
            defaultValue: true,
        },
    };

    const trigger = document.querySelector(".display-options-button");
    const dialog = document.getElementById("display-options-dialog");

    function readValue(option) {
        const url = new URL(window.location.href);
        const raw = url.searchParams.get(option.parameter);
        if (raw === null) return option.defaultValue;
        return raw === "1";
    }

    function currentState() {
        return Object.fromEntries(Object.entries(options).map(([key, option]) => [key, readValue(option)]));
    }

    function updateUrl(state) {
        const url = new URL(window.location.href);
        Object.entries(options).forEach(([key, option]) => {
            if (state[key] === option.defaultValue) url.searchParams.delete(option.parameter);
            else url.searchParams.set(option.parameter, state[key] ? "1" : "0");
        });
        window.history.replaceState(window.history.state, "", url);
    }

    function setOption(key, value, announce = true, writeUrl = true) {
        if (!options[key]) return;
        const state = currentState();
        state[key] = Boolean(value);
        if (writeUrl) updateUrl(state);
        document.documentElement.dataset.displayWrappers = state.wrappers ? "on" : "off";
        document.documentElement.dataset.displayBetaReduce = state.betaReduce ? "on" : "off";
        document.documentElement.dataset.displayStyle = state.displayStyle ? "on" : "off";
        Object.keys(options).forEach(option => document.querySelectorAll(`[data-display-option="${option}"]`).forEach(item => {
            item.setAttribute("aria-checked", state[option] ? "true" : "false");
            item.classList.toggle("is-enabled", state[option]);
        }));
        window.PS4HTMLNavigationState?.carryToLinks();
        if (announce) document.dispatchEvent(new CustomEvent("ps4html:displaychange", { detail: state }));
    }

    function openDialog() {
        if (!dialog || dialog.open) return;
        dialog.showModal();
        trigger?.setAttribute("aria-expanded", "true");
    }

    function closePalettes() {
        dialog?.querySelectorAll(".display-option-palette:not([hidden])").forEach(palette => {
            palette.hidden = true;
            palette.closest(".display-option-color").querySelector(".display-option-swatch").setAttribute("aria-expanded", "false");
        });
    }

    function toggleColor(swatch) {
        const palette = swatch.closest(".display-option-color").querySelector(".display-option-palette");
        const open = palette.hidden;
        closePalettes();
        palette.hidden = !open;
        swatch.setAttribute("aria-expanded", open ? "true" : "false");
    }

    function chooseColor(color) {
        const wrapper = color.closest(".display-option-color");
        const swatch = wrapper.querySelector(".display-option-swatch");
        wrapper.querySelectorAll("[data-display-color]").forEach(item => {
            item.setAttribute("aria-selected", item === color ? "true" : "false");
        });
        swatch.style.setProperty("--swatch", color.dataset.displayColor);
        closePalettes();
        swatch.focus();
    }

    dialog?.addEventListener("close", () => {
        closePalettes();
        trigger?.setAttribute("aria-expanded", "false");
    });

    document.addEventListener("click", event => {
        const target = event.target;
        if (target.closest?.(".display-options-button")) {
            openDialog();
            return;
        }
        if (!dialog?.open) return;
        if (target === dialog || target.closest(".display-options-dialog-close")) {
            dialog.close();
            return;
        }
        const swatch = target.closest(".display-option-swatch");
        const color = target.closest("[data-display-color]");
        if (swatch) {
            toggleColor(swatch);
            return;
        }
        if (color) {
            chooseColor(color);
            return;
        }
        closePalettes();
        const item = target.closest("[data-display-option]");
        if (item) {
            const key = item.dataset.displayOption;
            setOption(key, !(currentState()[key]));
        }
    });

    function updateProofIndent(input) {
        const indent = Number(input.value);
        document.documentElement.style.setProperty("--proof-indent", `${indent}px`);
        document.documentElement.style.setProperty("--proof-inset", `${indent * 3 / 5}px`);
        input.closest(".display-option-control").querySelector(".display-option-output").textContent = indent;
        document.dispatchEvent(new Event("ps4html:layoutchange"));
    }

    document.addEventListener("input", event => {
        const input = event.target;
        if (!input.matches?.("[data-display-indent]")) return;
        updateProofIndent(input);
    });

    document.addEventListener("change", event => {
        const input = event.target;
        if (!input.matches?.('[data-display-placeholder="number"]')) return;
        const value = input.value === "" ? NaN : Math.round(Number(input.value));
        input.value = Number.isNaN(value)
            ? input.defaultValue
            : Math.min(Number(input.max), Math.max(Number(input.min), value));
    });

    window.addEventListener("popstate", () => {
        const state = currentState();
        Object.keys(options).forEach(key => setOption(key, state[key], false, false));
    });

    // Scripts that read these datasets at DOMContentLoaded run after this file
    // has executed, so the initial state must be applied before that event.
    Object.keys(options).forEach(key => setOption(key, currentState()[key], false, false));

    window.addEventListener("DOMContentLoaded", () => {
        const state = currentState();
        Object.keys(options).forEach(key => setOption(key, state[key], false, false));
        document.querySelectorAll("[data-display-indent]").forEach(updateProofIndent);
    });
})();
