import html
from pathlib import Path
from string import Template

from PS4HTML.highlight import code_label_markup, highlight_code
from PS4HTML.i18n import tr
from PS4HTML.Rules.inline_text import InlineTextRenderer


TEMPLATE_PROOF_TEXT = Template(
    (Path(__file__).absolute().parent.parent / "Templates" / "proof_text.html").read_text()
)
TEMPLATE_PROOF_TEXT_PLAIN = Template(
    (Path(__file__).absolute().parent.parent / "Templates" / "proof_text_plain.html").read_text()
)
TEMPLATE_ELAB = Template(
    (Path(__file__).absolute().parent.parent / "Templates" / "elab.html").read_text()
)


class ProofTextRenderer(InlineTextRenderer):
    def __init__(self, labels, build_root, current_output, *, expression_resolver=None,
                 lean2tex_config=None, interactions=None, language="en"):
        super().__init__(labels, build_root, current_output)
        self.expression_resolver = expression_resolver
        self.lean2tex_config = lean2tex_config
        self.interactions = interactions
        self.language = language

    def _elab(self, value, *, parent="Text", display=None):
        if self.expression_resolver is None:
            return self._unsupported("elab")
        reference = value.get("expr") if isinstance(value, dict) else None
        try:
            expression = self.expression_resolver.resolve(reference)
            from Lean2TeX.core import Expr2TeX
            renderer = Expr2TeX.from_config(self.lean2tex_config) if self.lean2tex_config else Expr2TeX()
            renderer.interactions = self.interactions
            language = getattr(self, "language", "en")
            renderer.language_panel = language
            return renderer.render(expression, parent=parent, language=language, display=display)
        except Exception as error:
            return f'<span class="unsupported-inline" title="{html.escape(str(error), quote=True)}">Unsupported elab</span>'

    def _inline(self, inline):
        if isinstance(inline, dict) and len(inline) == 1:
            tag, value = next(iter(inline.items()))
            if tag == "elab" and isinstance(value, dict) and isinstance(value.get("term"), dict):
                return self._elab(value["term"], parent="Text", display="option")
        return super()._inline(inline)

    def render_elab(self, value, source=None) -> str:
        formula = f'<div class="proof-elab">{self._elab(value, parent="Formula", display="always")}</div>'
        if source is None:
            return formula
        highlighted, _applied = highlight_code(source, "lean", theme="light")
        return TEMPLATE_ELAB.substitute(
            formula=formula,
            source=highlighted,
            source_label=code_label_markup("lean"),
            copy_source=html.escape(source, quote=True),
            copy_label=html.escape(tr("proof.copy_source", self.language), quote=True),
        )

    def render(self, value, source=None) -> str:
        blocks = value.get("blocks", []) if isinstance(value, dict) else []
        if source is None:
            return TEMPLATE_PROOF_TEXT_PLAIN.substitute(content=self._blocks(blocks))
        highlighted, _applied = highlight_code(source, "tex", theme="light")
        copy_label = html.escape(tr("proof.copy_source", self.language), quote=True)
        return TEMPLATE_PROOF_TEXT.substitute(
            content=self._blocks(blocks),
            source=highlighted,
            source_label=code_label_markup("ProofText"),
            copy_source=html.escape(source, quote=True),
            copy_label=copy_label,
        )

    def _blocks(self, blocks) -> str:
        if not isinstance(blocks, list):
            return self._unsupported("blocks")
        return "\n".join(self._block(block) for block in blocks)

    def _block(self, block) -> str:
        if not isinstance(block, dict) or len(block) != 1:
            return self._unsupported("block")
        tag, value = next(iter(block.items()))
        if not isinstance(value, dict):
            return self._unsupported(tag)

        if tag == "paragraph":
            return f'<p>{self._inlines(value.get("content", []))}</p>'
        if tag == "orderedList":
            return self._list(value, ordered = True)
        if tag == "unorderedList":
            return self._list(value, ordered = False)
        if tag == "quote":
            return f'<blockquote>{self._blocks(value.get("content", []))}</blockquote>'
        return self._unsupported(tag)

    def _list(self, value, ordered: bool) -> str:
        element = "ol" if ordered else "ul"
        start = value.get("start")
        start_attr = f' start="{start}"' if ordered and isinstance(start, int) and not isinstance(start, bool) and start != 1 else ""
        items = value.get("items", [])
        if not isinstance(items, list):
            return self._unsupported(f"{element} items")
        rendered = []
        for item in items:
            if not isinstance(item, dict):
                rendered.append(f'<li>{self._unsupported("list item")}</li>')
                continue
            ordinal = item.get("ordinal")
            item_value = (
                f' value="{ordinal}"'
                if ordered and isinstance(ordinal, int) and not isinstance(ordinal, bool)
                else ""
            )
            rendered.append(f'<li{item_value}>{self._blocks(item.get("content", []))}</li>')
        return f'<{element}{start_attr}>{"".join(rendered)}</{element}>'
