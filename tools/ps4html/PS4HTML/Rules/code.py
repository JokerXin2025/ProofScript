import html
from pathlib import Path
from string import Template

from PS4HTML.highlight import code_label_markup, highlight_code
from PS4HTML.i18n import tr
from PS4HTML.project import PS4HTMLError


TEMPLATE_CODE = Template((Path(__file__).absolute().parent.parent / "Templates" / "code.html").read_text())


def render_code(value, language="en") -> str:
    if not isinstance(value, dict):
        raise PS4HTMLError("Invalid code component")
    code_language, content = value.get("language"), value.get("content")
    if (code_language is not None and not isinstance(code_language, str)) or not isinstance(content, str):
        raise PS4HTMLError("Code component is missing required fields")
    highlighted, _applied = highlight_code(content, code_language or "", theme="light")
    return TEMPLATE_CODE.substitute(
        label=code_label_markup(code_language),
        source=highlighted,
        copy_source=html.escape(content, quote=True),
        copy_label=html.escape(tr("proof.copy_source", language), quote=True),
    )
