(function () {
    "use strict";
    // Scope "always" is fixed display style; "option" follows the display-style switch.
    function prefix(scope) {
        const enabled = scope === "always"
            || (scope === "option" && document.documentElement.dataset.displayStyle === "on");
        return enabled ? "\\displaystyle " : "";
    }

    function renderOptionMath() {
        document.querySelectorAll(".ps-option-math[data-ps-tex]").forEach(element => {
            try {
                katex.render(prefix("option") + element.dataset.psTex, element, {
                    throwOnError: false,
                    trust: context => context.command === "\\htmlData",
                });
            } catch (error) {
                console.error("PS4HTML display formula rendering failed", error);
            }
        });
        document.dispatchEvent(new Event("ps4html:layoutchange"));
    }

    window.PS4HTMLDisplayStyle = {prefix};
    document.addEventListener("DOMContentLoaded", renderOptionMath);
    document.addEventListener("ps4html:displaychange", renderOptionMath);
    window.addEventListener("popstate", () => setTimeout(renderOptionMath, 0));
})();
