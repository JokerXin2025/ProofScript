(function () {
    "use strict";

    const sidebar = document.querySelector("[data-declaration-search-enabled]");
    const dialog = document.getElementById("declaration-search-dialog");
    const trigger = document.querySelector("[data-declaration-search-open]");

    // Keep the protocol helpers inspectable in non-browser tests as well. The
    // page integration below requires the generated DOM, but the pure data
    // protocol does not.

    const input = dialog?.querySelector("[data-declaration-search-input]");
    const status = dialog?.querySelector("[data-declaration-search-status]");
    const results = dialog?.querySelector("[data-declaration-search-results]");
    const close = dialog?.querySelector("[data-declaration-search-close]");
    let scrollTimer = null;
    const language = () => document.documentElement.dataset.language ||
        document.documentElement.dataset.defaultLanguage || "en";
    const message = (key) => dialog?.dataset[`${key}${language() === "en" ? "En" : "Zh"}`] || key;
    const cache = {records: null, promise: null};
    const view = {status: null, count: 0};

    function normalize(value) {
        return String(value ?? "").normalize("NFKC").trim().replace(/\s+/g, " ").toLowerCase();
    }

    function entries(record, field, current) {
        const value = record?.value?.[field];
        if (!Array.isArray(value)) return [];
        return value.filter(entry => entry && entry.lang === current && typeof entry.value === "string" && entry.value.trim())
            .map(entry => entry.value.trim());
    }

    function leanName(target) {
        if (!Array.isArray(target)) return "";
        return target.map(part => {
            if (typeof part === "number") return String(part);
            const text = String(part);
            return /^[^\W\d][\w'!?]*$/u.test(text) ? text : `«${text}»`;
        }).join(".");
    }

    function declarations(records) {
        if (!Array.isArray(records)) return [];
        return records.filter(record => record?.identity?.kind === "decl" && Array.isArray(record.identity.target))
            .map(record => ({record, leanName: leanName(record.identity.target)}))
            .sort((left, right) => left.leanName.localeCompare(right.leanName));
    }

    function match(entry, query, current) {
        const names = entries(entry.record, "names", current);
        const tags = entries(entry.record, "tags", current);
        if (!query) return 0;
        let score = 0;
        for (const value of names) {
            const text = normalize(value);
            if (text === query) score = Math.max(score, 100);
            else if (text.startsWith(query)) score = Math.max(score, 80);
            else if (text.includes(query)) score = Math.max(score, 60);
        }
        for (const value of tags) {
            const text = normalize(value);
            if (text === query) score = Math.max(score, 90);
            else if (text.startsWith(query)) score = Math.max(score, 70);
            else if (text.includes(query)) score = Math.max(score, 50);
        }
        return score;
    }

    function currentEntries(query) {
        const current = language();
        const normalized = normalize(query);
        return declarations(cache.records).map(entry => ({
            ...entry,
            names: entries(entry.record, "names", current),
            tags: entries(entry.record, "tags", current),
            score: match(entry, normalized, current),
        })).filter(entry => !normalized || entry.score > 0)
            .sort((left, right) => right.score - left.score || left.leanName.localeCompare(right.leanName));
    }

    function setStatus(kind, count = 0) {
        view.status = kind;
        view.count = count;
        const text = kind === "all" ? "" :
            kind === "count" ? message("searchCount").replace("{count}", String(count)) :
            kind === "loading" ? message("searchLoading") :
            kind === "error" ? message("searchError") : message("searchEmpty");
        status.textContent = text;
    }

    function tooltipData(entry) {
        const facts = entry.record?.facts || {};
        const type = typeof facts.declarationType === "string" ? facts.declarationType : null;
        const kind = typeof facts.declarationKind === "string" ? facts.declarationKind : null;
        const arity = entry.record?.value?.arity;
        return {
            category: "concept",
            entity: {
                leanName: entry.leanName,
                declaration: kind || type ? {kind, type} : null,
            },
            occurrence: {
                expressionText: entry.leanName,
                expressionType: type,
                leanName: entry.leanName,
                rawArgumentCount: Number.isInteger(arity) ? arity : null,
            },
        };
    }

    // Keep the protocol helpers inspectable for the small Node-side regression
    // test without making the browser renderer depend on a second implementation.
    window.PS4HTMLDeclarationSearch = {normalize, entries, leanName, declarations, match, tooltipData, resultName};
    if (!sidebar || !dialog || !trigger) return;

    function renderTooltip(entry, detail) {
        const renderer = window.PS4HTMLExpressionTooltip;
        if (!renderer?.render) return;
        const tooltip = renderer.render(
            tooltipData(entry), window.PS4HTMLExpressionTranslations, false,
            {embedded: true},
        );
        detail.append(tooltip);
    }

    function renderTags(entry, parent) {
        if (!entry.tags.length) return;
        const tags = document.createElement("span");
        tags.className = "declaration-search-result-tags";
        tags.setAttribute("aria-label", message("searchTags"));
        for (const value of entry.tags) {
            const tag = document.createElement("span");
            tag.className = "declaration-search-result-tag";
            tag.textContent = value;
            tags.append(tag);
        }
        parent.append(tags);
    }

    function resultName(entry) {
        return entry.names[0] || null;
    }

    function render(preserveExpanded = false) {
        if (!cache.records) return;
        const expanded = preserveExpanded ? new Set(
            [...results.querySelectorAll(".declaration-search-result.is-expanded")]
                .map(item => item.dataset.declarationName)
        ) : new Set();
        results.replaceChildren();
        const found = currentEntries(input.value);
        if (!normalize(input.value)) setStatus("all");
        else setStatus("count", found.length);
        if (!found.length) {
            setStatus("empty");
            return;
        }
        for (const [index, entry] of found.entries()) {
            const item = document.createElement("article");
            item.className = "declaration-search-result";
            item.dataset.declarationName = entry.leanName;
            const button = document.createElement("button");
            button.type = "button";
            button.className = "declaration-search-result-toggle";
            button.id = `declaration-search-result-toggle-${index}`;
            button.setAttribute("aria-label", resultName(entry) || entry.leanName);
            button.setAttribute("aria-expanded", "false");
            const headerContent = document.createElement("span");
            headerContent.className = "declaration-search-result-header-content";
            const identityLine = document.createElement("span");
            identityLine.className = "declaration-search-result-identity";
            const lean = document.createElement("code");
            lean.className = "declaration-search-result-lean-name";
            lean.textContent = entry.leanName;
            if (resultName(entry)) {
                const name = document.createElement("span");
                name.className = "declaration-search-result-name";
                name.textContent = resultName(entry);
                identityLine.append(name);
            }
            identityLine.append(lean);
            headerContent.append(identityLine);
            renderTags(entry, headerContent);
            button.append(headerContent);
            const detail = document.createElement("div");
            detail.className = "declaration-search-result-detail";
            detail.id = `declaration-search-result-detail-${index}`;
            detail.setAttribute("role", "region");
            detail.setAttribute("aria-labelledby", button.id);
            button.setAttribute("aria-controls", detail.id);
            detail.setAttribute("aria-hidden", "true");
            detail.inert = true;
            const detailOverflow = document.createElement("div");
            detailOverflow.className = "declaration-search-result-detail-overflow";
            detail.append(detailOverflow);
            const setExpanded = open => {
                if (open && !detail.querySelector(".ps-expression-tooltip")) renderTooltip(entry, detailOverflow);
                detail.setAttribute("aria-hidden", open ? "false" : "true");
                detail.inert = !open;
                button.setAttribute("aria-expanded", open ? "true" : "false");
                item.classList.toggle("is-expanded", open);
            };
            item.addEventListener("click", event => {
                // The whole result card is the disclosure control. Its detail
                // panel remains interactive once open and must not collapse
                // merely because one of its fields was clicked.
                if (detail.contains(event.target)) return;
                const open = detail.getAttribute("aria-hidden") === "true";
                setExpanded(open);
            });
            item.append(button, detail);
            results.append(item);
            if (expanded.has(entry.leanName)) setExpanded(true);
        }
    }

    async function load() {
        if (cache.records) return cache.records;
        if (cache.promise) return cache.promise;
        const url = sidebar.dataset.declarationSearchUrl;
        if (!url) throw new Error("missing declaration search URL");
        setStatus("loading");
        cache.promise = fetch(url).then(response => {
            if (!response.ok) throw new Error(`HTTP ${response.status}`);
            return response.json();
        }).then(data => {
            if (!data || !Array.isArray(data.records)) throw new Error("invalid declaration search data");
            cache.records = data.records;
            return cache.records;
        }).finally(() => { cache.promise = null; });
        return cache.promise;
    }

    async function open() {
        if (trigger.disabled) return;
        trigger.setAttribute("aria-expanded", "true");
        dialog.showModal();
        input.focus();
        try {
            await load();
            render();
        } catch (_) {
            setStatus("error");
            results.replaceChildren();
        }
    }

    function updateLanguage() {
        dialog.querySelectorAll("[data-search-zh]").forEach(element => {
            element.textContent = language() === "en" ? element.dataset.searchEn : element.dataset.searchZh;
        });
        input.placeholder = language() === "en" ? input.dataset.searchPlaceholderEn : input.dataset.searchPlaceholderZh;
        input.setAttribute("aria-label", input.placeholder);
        trigger.setAttribute("aria-label", message("searchTitle"));
        trigger.title = trigger.getAttribute("aria-label");
        close.setAttribute("aria-label", message("searchClose"));
        close.title = close.getAttribute("aria-label");
        if (cache.records) render(true);
        else if (view.status) setStatus(view.status, view.count);
    }

    trigger.addEventListener("click", open);
    close.addEventListener("click", () => { dialog.close(); trigger.setAttribute("aria-expanded", "false"); });
    dialog.addEventListener("close", () => {
        trigger.setAttribute("aria-expanded", "false");
        trigger.focus();
    });
    dialog.addEventListener("click", event => {
        // A native dialog reports clicks on its own element for the backdrop.
        // Only close when the pointer is strictly outside the dialog box;
        // clicks on any non-button content inside must remain inert.
        if (event.target !== dialog) return;
        const rect = dialog.getBoundingClientRect();
        const outside = event.clientX < rect.left || event.clientX > rect.right ||
            event.clientY < rect.top || event.clientY > rect.bottom;
        if (outside) dialog.close();
    });
    input.addEventListener("input", render);
    results.addEventListener("scroll", () => {
        results.classList.add("is-scrolling");
        window.clearTimeout(scrollTimer);
        scrollTimer = window.setTimeout(() => results.classList.remove("is-scrolling"), 1000);
    }, {passive: true});
    document.addEventListener("ps4html:languagechange", updateLanguage);
    document.addEventListener("DOMContentLoaded", updateLanguage);
    updateLanguage();
})();
