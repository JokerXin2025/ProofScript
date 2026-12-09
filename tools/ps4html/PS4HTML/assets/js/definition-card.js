(function () {
    "use strict";

    document.addEventListener("DOMContentLoaded", () => {
        document.querySelectorAll(".definition-card").forEach(card => {
            const stage = card.querySelector(".definition-stage");
            if (!stage) return;
            const panes = Array.from(stage.querySelectorAll(":scope > .definition-pane"));
            if (panes.length !== 2) return;

            const sync = () => {
                const front = panes.find(pane => pane.classList.contains("is-front")) || panes[0];
                panes.forEach(pane => {
                    const isFront = pane === front;
                    pane.classList.toggle("is-front", isFront);
                    pane.classList.toggle("is-rear", !isFront);
                    pane.setAttribute("role", isFront ? "group" : "button");
                    if (isFront) {
                        pane.removeAttribute("tabindex");
                        pane.removeAttribute("title");
                        pane.setAttribute("aria-label", pane.dataset.paneLabel || "");
                    } else {
                        pane.setAttribute("tabindex", "0");
                        pane.setAttribute("title", pane.dataset.bringForwardLabel || "");
                        pane.setAttribute("aria-label", pane.dataset.bringForwardLabel || "");
                    }
                });
                stage.dataset.frontPane = front.dataset.definitionPane;
                card.dataset.frontPane = front.dataset.definitionPane;
            };

            const bringForward = pane => {
                if (!pane.classList.contains("is-rear")) return;
                panes.forEach(item => item.classList.toggle("is-front", item === pane));
                sync();
                document.dispatchEvent(new Event("ps4html:layoutchange"));
            };

            panes.forEach(pane => {
                pane.addEventListener("click", event => {
                    if (!pane.classList.contains("is-rear")) return;
                    // Expression tooltips, links, and controls inside a card keep
                    // their own interactions; the exposed card surface raises it.
                    if (event.target?.closest?.("a, button, input, select, textarea, summary, " +
                            "[contenteditable='true'], [data-l2t-ref], [data-ps-expr-fragment]")) return;
                    bringForward(pane);
                });
                pane.addEventListener("keydown", event => {
                    if (event.target !== pane || !pane.classList.contains("is-rear")) return;
                    if (event.key !== "Enter" && event.key !== " ") return;
                    event.preventDefault();
                    bringForward(pane);
                });
            });

            sync();
        });
    });
})();
