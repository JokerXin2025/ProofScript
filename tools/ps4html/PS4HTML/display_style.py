"""Static formulas whose display size follows the display-style option.

Expression roots carry their scope in the render-root table. Formulas that are
plain strings, such as theorem parameters and literal math in strategy text,
are emitted as elements that the browser renders from their TeX source.
"""

import html

OPTION_MATH_CLASS = "ps-option-math"


def option_math(tex: str) -> str:
    if not tex:
        return ""
    if "[[PS4HTML-" in tex:
        return html.escape(f"${tex}$")
    return f'<span class="{OPTION_MATH_CLASS}" data-ps-tex="{html.escape(tex, quote=True)}"></span>'


def delimited_html(text: str) -> str:
    """Escape text whose $...$ segments are math, and emit those segments as option math."""
    pieces = text.split("$")
    if len(pieces) % 2 == 0:
        return html.escape(text)
    return "".join(option_math(piece) if index % 2 else html.escape(piece)
                   for index, piece in enumerate(pieces))
