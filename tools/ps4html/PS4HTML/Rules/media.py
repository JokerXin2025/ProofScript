import base64
import hashlib
import html
import mimetypes
import re
import xml.etree.ElementTree as ET
from pathlib import Path
from string import Template

from PS4HTML.i18n import tr
from PS4HTML.project import PS4HTMLError
from PS4HTML.schema import ResourceLoader
from PS4HTML.highlight import code_label_markup, highlight_code


ET.register_namespace("", "http://www.w3.org/2000/svg")
ET.register_namespace("xlink", "http://www.w3.org/1999/xlink")

TEMPLATE_DIR = Path(__file__).absolute().parent.parent / "Templates"
TEMPLATE_MEDIA = Template((TEMPLATE_DIR / "media.html").read_text())
TEMPLATE_MEDIA_ERROR = Template((TEMPLATE_DIR / "media_error.html").read_text())


def _controls(language, flip_title=None):
    """Zoom control, plus a source flip button when the component has LaTeX source."""
    flip = ""
    if flip_title is not None:
        title = html.escape(flip_title, quote=True)
        back = html.escape(tr("media.back_result", language), quote=True)
        flip = (f'<button class="flip-btn page-media-flip-button" type="button" title="{title}" '
                f'data-front-title="{title}" data-back-title="{back}">'
                '<i class="codicon codicon-file-code"></i></button>')
    zoom = html.escape(tr("media.zoom", language), quote=True)
    return f"""  <div class="page-media-controls">
    <label class="page-media-zoom-control" title="{zoom}">
      <span class="page-media-zoom-value">100%</span>
      <input class="page-media-zoom-slider" type="range" min="50" max="200" value="100" step="5" aria-label="{zoom}">
    </label>
    {flip}
  </div>"""


def _body(uri, alt, source_code, language):
    """The image, with a reverse face showing the highlighted LaTeX source when it exists."""
    image = f'<img src="{html.escape(uri, quote=True)}" alt="{html.escape(alt, quote=True)}">'
    if source_code is None:
        return image
    highlighted = highlight_code(source_code, "latex", theme="light")[0]
    copy_label = html.escape(tr("proof.copy_source", language), quote=True)
    return (
        '<div class="proof-flip-inner page-media-flip-inner">'
        f'<div class="proof-flip-front page-media-flip-front">{image}</div>'
        '<div class="proof-flip-back proof-source-card page-media-flip-back">'
        f'<div class="code-block">{code_label_markup("latex")}'
        f'<pre><code>{highlighted}</code></pre>'
        f'<button class="code-copy" type="button" data-code-block="{html.escape(source_code, quote=True)}" '
        f'aria-label="{copy_label}" title="{copy_label}"><i class="codicon codicon-copy" aria-hidden="true"></i></button>'
        '</div></div></div>'
    )


def render_latex(value, label, project_root: Path | None = None,
                 resource_loader: ResourceLoader | None = None, language="en") -> tuple[str, list[dict]]:
    source = value.get("source") if isinstance(value, dict) else None
    if not isinstance(source, dict) or source.get("lang") != "latex" or not isinstance(source.get("code"), str):
        return _error("LaTeX", "LaTeX component is missing source")
    return _render_svg_component(value, source["code"], label, project_root, resource_loader,
                                 name="LaTeX", alt="LaTeX SVG", language=language)


def render_page_svg(value, label, project_root: Path | None = None,
                    resource_loader: ResourceLoader | None = None, language="en") -> tuple[str, list[dict]]:
    return _render_svg_component(value, None, label, project_root, resource_loader,
                                 name="SVG", alt="SVG", language=language)


def _render_svg_component(value, source_code, label, project_root, resource_loader, *, name, alt, language):
    if not isinstance(value, dict):
        return _error(name, f"Invalid {name} component")
    title, svg = value.get("title"), value.get("svg")
    if isinstance(svg, dict):
        if project_root is None:
            return _error(_title(title, name), f"{name} resource requires a project root")
        try:
            loader = resource_loader or ResourceLoader(project_root)
            svg = loader.read_text(svg, "image/svg+xml")
        except PS4HTMLError as error:
            return _error(_title(title, name), str(error))
    if not isinstance(svg, str):
        return _error(name, f"{name} component is missing required fields")
    try:
        svg = _sanitize_svg(svg)
    except ValueError as error:
        return _error(_title(title, name), str(error))
    anchor = f"figure-{label}" if isinstance(label, str) else ""
    encoded = base64.b64encode(svg.encode("utf-8")).decode("ascii")
    return TEMPLATE_MEDIA.substitute(
        kind="svg",
        anchor=html.escape(anchor, quote=True),
        controls=_controls(language, tr("media.view_latex_source", language) if source_code is not None else None),
        body=_body(f"data:image/svg+xml;base64,{encoded}", alt, source_code, language),
        caption=_caption(title),
        source_block="",
    ), []


def render_figure(value, export_root: Path, label, language="en") -> tuple[str, list[dict]]:
    if not isinstance(value, dict):
        return _error("Figure", "Invalid figure component")
    title, resource, extension = value.get("title"), value.get("path"), value.get("extension")
    if not isinstance(resource, str) or not isinstance(extension, str):
        return _error("Figure", "Figure component is missing required fields")
    descriptor = value.get("resource", {}).get("$resource") if isinstance(value.get("resource"), dict) else None
    if not isinstance(descriptor, dict) or descriptor.get("path") != resource or not resource.startswith(".ProofScript/resources/"):
        raise PS4HTMLError("Figure has no matching exported resource")
    path = (export_root / resource.removeprefix(".ProofScript/")).resolve()
    try:
        path.relative_to(export_root.resolve())
    except ValueError:
        return _error(_title(title, "Figure"), "Figure resource escapes the Lean project")
    try:
        content = path.read_bytes()
    except OSError as error:
        return _error(_title(title, "Figure"), f"Unable to read figure resource: {error}")
    if hashlib.sha256(content).hexdigest() != descriptor.get("hash"):
        raise PS4HTMLError("Figure resource hash mismatch")
    mime = mimetypes.guess_type(path.name)[0]
    if mime is None:
        mime = "image/svg+xml" if extension.lower() == "svg" else f"image/{extension.lower()}"
    encoded = base64.b64encode(content).decode("ascii")
    return _render("figure", label, title, f"data:{mime};base64,{encoded}", path.name, resource, language), []


def _render(kind, label, title, uri, alt, source, language):
    anchor = f"figure-{label}" if isinstance(label, str) else ""
    return TEMPLATE_MEDIA.substitute(
        kind = kind,
        controls = _controls(language),
        anchor = html.escape(anchor, quote = True),
        caption = _caption(title),
        body = f'<img src="{html.escape(uri, quote = True)}" alt="{html.escape(alt, quote = True)}">',
        source_block = f'<span class="page-media-source" title="{html.escape(source, quote=True)}">{html.escape(source)}</span>',
    )


def _error(title, message):
    return TEMPLATE_MEDIA_ERROR.substitute(
        title = html.escape(str(title)), message = html.escape(message)
    ), [{"kind": "media-error", "message": message}]


def _title(title, fallback):
    return title if isinstance(title, str) and title else fallback


def _caption(title):
    """A figure caption exists only when the component has a title."""
    if not isinstance(title, str) or not title:
        return ""
    return f"<figcaption>{html.escape(title)}</figcaption>"


def _sanitize_svg(source: str) -> str:
    try:
        root = ET.fromstring(source)
    except ET.ParseError as error:
        raise ValueError(f"Invalid SVG resource: {error}") from error
    if root.tag.split("}")[-1].lower() != "svg":
        raise ValueError("SVG resource root must be an SVG element")

    unsafe_tags = {"script", "foreignobject", "iframe", "object", "embed"}
    external_url = re.compile(r"(?:https?:|//|data:|javascript:)", re.IGNORECASE)
    for parent in root.iter():
        for child in list(parent):
            if child.tag.split("}")[-1].lower() in unsafe_tags:
                parent.remove(child)
        for attribute, value in list(parent.attrib.items()):
            name = attribute.split("}")[-1].lower()
            if name.startswith("on"):
                del parent.attrib[attribute]
            elif name in {"href", "src"} and external_url.match(value.strip()):
                del parent.attrib[attribute]
            elif name == "style" and re.search(r"url\s*\(\s*['\"]?(?:https?:|//|data:|javascript:)", value, re.IGNORECASE):
                del parent.attrib[attribute]
    return ET.tostring(root, encoding="unicode")
