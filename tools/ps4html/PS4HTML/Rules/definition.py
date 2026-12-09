"""Render a compiled Lean definition page component."""

from __future__ import annotations

import html
import re
from pathlib import Path
from string import Template

from Lean2TeX import Expr2TeX
from Lean2TeX.names import select_name
from PS4HTML.i18n import tr
from PS4HTML.info import name_text, printed_name_key


TEMPLATE_DEFINITION = Template(
    (Path(__file__).absolute().parent.parent / "Templates" / "definition.html").read_text()
)


def _definition_form(form: str, language: str) -> str:
    return tr("definition.abbrev" if form == "abbrev" else "definition.def", language)


_RENDER_ROOT = re.compile(
    r"(\[\[PS4HTML-ROOT-(r[0-9]+)\]\])(.*?)(\[\[PS4HTML-ENDROOT-\2\]\])",
    re.DOTALL,
)


def _math(value: str) -> str:
    """Wrap a definition formula without splitting an expression render root.

    Definition expressions are rendered in formula mode, so ``Expr2TeX``
    returns bare TeX.  With interactions enabled it also surrounds the TeX
    with render-root markers.  Putting the delimiters around those markers
    produces ``$<span>...</span>$`` after marker materialization; KaTeX's
    auto-renderer cannot match delimiters across an element and leaves the
    dollar signs visible.  Keep the delimiters inside the root instead, so
    both the initial auto-render pass and the interactive renderer receive a
    complete formula.
    """
    escaped = html.escape(value)

    def wrap_root(match: re.Match[str]) -> str:
        return f"{match.group(1)}${match.group(3)}${match.group(4)}"

    return _RENDER_ROOT.sub(wrap_root, escaped) if _RENDER_ROOT.search(escaped) else f"${escaped}$"


class DefinitionRenderer:
    def __init__(self, *, config, interactions, bundle, diagnostics, default_language="en"):
        self.config = config
        self.interactions = interactions
        self.bundle = bundle
        self.diagnostics = diagnostics
        self.default_language = default_language

    def render(self, value, page, index, verso):
        declaration = value["declaration"]
        declaration_name = name_text(list(printed_name_key(declaration)))
        fields = self.config.declaration_info[declaration_name]
        resolver = self.bundle.definitions[(self.bundle.project_id, printed_name_key(declaration))]
        resolver = resolver["resolver"]
        owner = f"definition:{self.bundle.project_id}:{declaration_name}"
        panels = []
        code = value["code"]
        languages = getattr(self.bundle, "languages", None) or ("zh", "en")
        source_fragments = {language: verso.fragment(page.module, index, language)
                            for language in languages}
        anchor = f"definition-{declaration_name}"
        for language in languages:
            renderer = Expr2TeX.from_config(self.config)
            renderer.interactions = self.interactions
            renderer.theorem_id = owner
            renderer.language_panel = language
            name = select_name(fields["names"], language, declaration_name)
            head = renderer.render(resolver.resolve_at(("head",)), parent="Formula", language=language,
                                   label=fields.get("default_template"))
            body = renderer.render(resolver.resolve_at(("body",)), parent="Formula", language=language)
            head, body = _math(head), _math(body)
            hidden = "" if language == self.default_language else " hidden"
            source_title = html.escape(tr("proof.source_title", language), quote=True)
            back_title = html.escape(tr("definition.back_title", language), quote=True)
            copy_label = html.escape(tr("proof.copy_source", language), quote=True)
            pane_head = html.escape(_definition_form(value["form"], language), quote=True)
            pane_body = html.escape(tr("definition.body", language), quote=True)
            bring_head = html.escape(tr("definition.bring_head", language), quote=True)
            bring_body = html.escape(tr("definition.bring_body", language), quote=True)
            panels.append(TEMPLATE_DEFINITION.substitute(
                form=html.escape(value["form"], quote=True),
                anchor=html.escape(anchor if language == "zh" else f"{anchor}-{language}", quote=True),
                owner=html.escape(owner, quote=True), language=language, hidden=hidden,
                source_title=source_title, back_title=back_title,
                pane_head=pane_head, pane_body=pane_body,
                bring_head=bring_head, bring_body=bring_body,
                head=head, body=body,
                source_fragment=source_fragments[language],
                source=html.escape(code, quote=True), copy_label=copy_label,
            ))
            self.diagnostics.extend({
                "definition": name, "language": language, **diagnostic
            } for diagnostic in renderer.diagnostics_dict())
        return "\n\n".join(panels)
