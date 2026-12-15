import html

from PS4HTML.i18n import select_translation
from PS4HTML.Rules.inline_text import InlineTextRenderer


class TitleRenderer(InlineTextRenderer):
    def render(self, value, *, label, lang, translations=None, languages=None, default_language="en") -> str:
        if not isinstance(value, dict):
            return self._unsupported("title")
        level = value.get("level")
        if not isinstance(level, int) or isinstance(level, bool):
            level = 1
        level = max(1, level)
        visual_level = min(5, level)
        anchor = f' id="heading-{html.escape(label, quote=True)}"' if isinstance(label, str) and label else ""
        aria_level = f' aria-level="{level}"' if level > 5 else ""
        arrows = (
            f'<span class="page-title-depth" aria-hidden="true">{"→" * (level - 5)}</span>'
            if level > 5 else ""
        )
        if translations and languages:
            default_inlines = value.get("content", [])
            comp_lang = lang or "en"
            spans = []
            for language in languages:
                translation = select_translation(language, translations, comp_lang)
                inlines = translation["value"].get("content", []) if translation else default_inlines
                hidden = "" if language == default_language else " hidden"
                spans.append(
                    f'<span data-language-panel="{html.escape(language, quote=True)}"{hidden}>'
                    f'{self._inlines(inlines)}</span>'
                )
            content = "".join(spans)
        else:
            content = self._inlines(value.get("content", []))
        return (
            f'<h{visual_level} class="page-title page-title-level-{visual_level} proof-text"'
            f' data-title-level="{level}"{aria_level}{anchor}>{arrows}{content}</h{visual_level}>'
        )
