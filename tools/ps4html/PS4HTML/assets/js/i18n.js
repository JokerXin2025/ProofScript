(function () {
    "use strict";
    const root = document.documentElement;
    const defaultLanguage = () => root.dataset.defaultLanguage || "en";
    const language = () => root.dataset.language || defaultLanguage();
    const chain = code => [code, defaultLanguage(), "en"];

    const parse = value => {
        if (!value) return null;
        try { return JSON.parse(value); } catch (_) { return null; }
    };

    const pick = (values, code = language()) => {
        if (!values || typeof values !== "object") return "";
        for (const candidate of chain(code)) {
            if (typeof values[candidate] === "string") return values[candidate];
        }
        return Object.values(values).find(value => typeof value === "string") || "";
    };

    const apply = (scope = document) => {
        scope.querySelectorAll("[data-i18n]").forEach(element => {
            element.textContent = pick(parse(element.dataset.i18n));
        });
        scope.querySelectorAll("[data-i18n-placeholder]").forEach(element => {
            element.placeholder = pick(parse(element.dataset.i18nPlaceholder));
        });
    };

    window.PS4HTMLI18n = {
        language,
        defaultLanguage,
        text: pick,
        values: element => parse(element?.dataset.i18n),
        messageValues: (container, key) => parse(container?.dataset.messages)?.[key] || null,
        message(container, key) {
            const values = parse(container?.dataset.messages)?.[key];
            return values ? pick(values) : key;
        },
        set(element, values) {
            element.dataset.i18n = JSON.stringify(values);
            element.textContent = pick(values);
        },
        expression(key, code = language()) {
            const translations = window.PS4HTMLExpressionTranslations || {};
            for (const candidate of chain(code)) {
                const value = translations[candidate]?.[key];
                if (typeof value === "string") return value;
            }
            return key;
        },
        apply,
    };

    document.addEventListener("ps4html:languagechange", () => apply());
})();
