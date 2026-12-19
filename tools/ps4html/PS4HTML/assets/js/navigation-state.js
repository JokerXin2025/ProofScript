(function () {
    "use strict";
    const parameter = "ps4html-templates";
    const base = new URL(document.documentElement.dataset.projectBaseUrl || "./", window.location.href);
    const project = base.pathname.endsWith("/") ? base.pathname : `${base.pathname}/`;
    const projectId = document.documentElement.dataset.projectId || project;
    const pageParameters = [parameter, "ps-display-wrappers", "ps-display-beta-reduce", "ps-display-display-style", "ps4html-language", "ps4html-sidebar-width"];
    const limit = 8192;
    const maxEntries = 128;
    // Mirror Lean2TeX/builtin_styles.py. These identities may appear in a URL before
    // their rendering implementations become available in a page catalog.
    const builtinLabels = {
        lambda: ["mapsto", "fun", "typed"],
        application: ["call", "juxtaposed"],
        "forall.dependent": ["phrase", "symbol"],
        "forall.arrow": ["implies", "arrow"],
        let: ["where", "inline", "stacked"],
        "sort.level.zero": ["prop", "sort"],
        "sort.level.succ": ["compact", "structural"],
        "sort.level.max": ["compact", "structural"],
        "sort.level.imax": ["compact", "structural"],
        "sort.level.param": ["compact", "structural"],
        "sort.level.mvar": ["compact", "structural"],
        metavariable: ["question", "unknown"],
        "literal.nat": ["decimal", "chinese-simplified", "chinese-traditional", "greek-ionian", "roman"],
        "literal.str": ["plain", "strong", "code"],
    };
    const validBuiltinKey = (key, label) => {
        try {
            const value = JSON.parse(key);
            return Array.isArray(value) && value.length === 2 && value[0] === "builtin"
                && typeof value[1] === "string" && Object.hasOwn(builtinLabels, value[1])
                && builtinLabels[value[1]].includes(label);
        } catch (_) { return false; }
    };
    const validConstantKey = key => {
        try {
            const value = JSON.parse(key);
            return Array.isArray(value) && value.length === 2 && value[0] === "constant"
                && typeof value[1] === "string" && value[1].length > 0 && value[1].length < 512;
        } catch (_) { return false; }
    };
    const validLabel = label => typeof label === "string" && label.length > 0 && label.length < 128
        && /^[\x20-\x7e]+$/.test(label);
    const validOrdinal = value => Number.isSafeInteger(value) && value >= 0;
    const sortEntries = (a, b) => a[0] < b[0] ? -1 : a[0] > b[0] ? 1 : 0;
    const nonEmptyOrders = order => Object.entries(order).filter(([, list]) => list.length);
    const hasEntries = state => Object.keys(state.choices).length > 0 || nonEmptyOrders(state.order).length > 0;
    function decode(raw) {
        if (!raw || raw.length > limit) return null;
        try {
            const value = JSON.parse(raw);
            if (value.v !== 2 || value.project !== projectId || !Array.isArray(value.choices)
                    || !Array.isArray(value.order) || value.choices.length > maxEntries
                    || value.order.length > maxEntries) return null;
            const choices = Object.create(null);
            for (const entry of value.choices) {
                if (!Array.isArray(entry) || entry.length !== 2 || !validBuiltinKey(entry[0], entry[1])
                        || !validLabel(entry[1]) || Object.hasOwn(choices, entry[0])) return null;
                choices[entry[0]] = entry[1];
            }
            const order = Object.create(null);
            for (const entry of value.order) {
                if (!Array.isArray(entry) || entry.length !== 2 || !validConstantKey(entry[0])
                        || Object.hasOwn(order, entry[0]) || !Array.isArray(entry[1])
                        || entry[1].length > maxEntries || !entry[1].every(validOrdinal)
                        || new Set(entry[1]).size !== entry[1].length) return null;
                order[entry[0]] = entry[1];
            }
            return {choices, order};
        } catch (_) { return null; }
    }
    function encode(state) {
        return JSON.stringify({
            v: 2, project: projectId,
            choices: Object.entries(state.choices).sort(sortEntries),
            order: nonEmptyOrders(state.order).sort(sortEntries),
        });
    }
    function read() {
        const url = new URL(window.location.href);
        return decode(url.searchParams.get(parameter))
            || {choices: Object.create(null), order: Object.create(null)};
    }
    function destination(link) {
        const raw = link.getAttribute("href");
        if (!raw || raw.startsWith("#")) return null;
        let url;
        try { url = new URL(raw, window.location.href); } catch (_) { return null; }
        if (url.origin !== base.origin || !url.pathname.startsWith(project)
                || !/(?:\.html|\/)$/i.test(url.pathname)) return null;
        if (link.dataset?.psProjectId && link.dataset.psProjectId !== projectId) return null;
        return url;
    }
    function carryToUrl(url, state = read()) {
        const current = new URL(window.location.href);
        for (const key of pageParameters) {
            if (current.searchParams.has(key)) url.searchParams.set(key, current.searchParams.get(key));
            else url.searchParams.delete(key);
        }
        const encoded = encode(state);
        if (hasEntries(state) && encoded.length <= limit) url.searchParams.set(parameter, encoded);
        else url.searchParams.delete(parameter);
        return url;
    }
    function carryToLinks(state = read()) {
        document.querySelectorAll("a[href]").forEach(link => {
            const url = destination(link);
            if (!url) return;
            carryToUrl(url, state);
            link.setAttribute("href", url.protocol === "file:" ? url.href : `${url.pathname}${url.search}${url.hash}`);
        });
    }
    function save(state) {
        const encoded = encode(state);
        if (encoded.length > limit || Object.keys(state.choices).length > maxEntries
                || nonEmptyOrders(state.order).length > maxEntries) return false;
        const url = new URL(window.location.href);
        if (hasEntries(state)) url.searchParams.set(parameter, encoded);
        else url.searchParams.delete(parameter);
        window.history.replaceState(window.history.state, "", url);
        carryToLinks(state);
        return true;
    }
    window.PS4HTMLNavigationState = {read, save, carryToLinks, carryToUrl};
    document.addEventListener("DOMContentLoaded", () => carryToLinks());
    window.addEventListener("popstate", () => carryToLinks());
})();
