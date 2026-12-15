from string import Template
from pathlib import Path
from urllib.parse import quote as quote_url_path
from textwrap import indent
import os
import html
import json
import re
from contextvars import ContextVar
from itertools import count
from Lean2TeX import Expr2TeX
from Lean2TeX.configuration import EffectiveConfiguration
from PS4HTML.highlight import code_label_markup
from PS4HTML.i18n import SUPPORTED_LANGUAGES, TRANSLATIONS, active_languages, language_display_name, normalize_language, tr
from PS4HTML.recording import BRANCHES_FIELD, RULE_ID_FIELD, proof_steps
from PS4HTML.schema import Expression

_CURRENT_LANGUAGE = ContextVar("ps4html_language", default="zh")
_DASHBOARD_IDS = count(1)

PASS = 0
SORRY = 1
ERROR = 2

CURRENT_DIR = Path(__file__).absolute().parent
TEMPLATE_STEP = Template((CURRENT_DIR / "Templates/step.html").read_text())
TEMPLATE_CAL_STEP = Template((CURRENT_DIR / "Templates/cal_step.html").read_text())
TEMPLATE_DETAILS = Template((CURRENT_DIR / "Templates/details.html").read_text())
TEMPLATE_STRATEGY = Template((CURRENT_DIR / "Templates/strategy.html").read_text())
TEMPLATE_PROOF = Template((CURRENT_DIR / "Templates/proof.html").read_text())
TEMPLATE_PAGE = Template((CURRENT_DIR / "Templates/page.html").read_text())
TEMPLATE_ANNOTATION = Template((CURRENT_DIR / "Templates/annotation.html").read_text())


_PREFORMATTED = re.compile(r"(<pre\b[^>]*>.*?</pre\s*>)", re.I | re.S)


def indent_markup(markup: str, prefix: str) -> str:
    """Indent HTML layout without changing whitespace inside preformatted code."""
    return "".join(
        part if index % 2 else indent(part, prefix)
        for index, part in enumerate(_PREFORMATTED.split(markup))
    )


def render_step(tag, content, sort = "", style = "", dashboard = ""):
    dashboard_id = f"ps-proof-dashboard-{next(_DASHBOARD_IDS)}" if dashboard else ""
    return TEMPLATE_STEP.substitute(
        tag = tag,
        content = content,
        sort = sort,
        style = style,
        dashboard_class = " has-dashboard" if dashboard else "",
        header_open = (f'<div class="proof-step-header" role="button" tabindex="0" '
                       f'aria-expanded="false" aria-controls="{dashboard_id}" '
                       f'aria-label="证明步骤：{html.escape(html.unescape(re.sub(r"<[^>]*>", "", tag)), quote=True)}">'
                       if dashboard else ""),
        header_close = '</div>' if dashboard else "",
        dashboard = (f'<div class="proof-dashboard-reveal" id="{dashboard_id}" aria-hidden="true" inert>'
                     f'<div class="proof-dashboard-overflow">{dashboard}</div></div>' if dashboard else ""),
    )

def render_cal_step(tag, lhs, rel, rhs):
    """Assemble a chain row; rel is prepared HTML with any math delimiters."""
    return TEMPLATE_CAL_STEP.substitute(
        tag = tag,
        lhs = lhs,
        rel = rel,
        rhs = rhs,
    )

def render_details(open, tag, title, content):
    return TEMPLATE_DETAILS.substitute(
        open = "open" if open else "close",
        tag = tag,
        title = title,
        content = indent_markup(content, "    ")
    )

def render_strategy(sort, tag, content, style = ""):
    return TEMPLATE_STRATEGY.substitute(
        sort = sort,
        tag = tag,
        content = indent_markup(content, "    "),
        style = style,
    )

def render_annotation(sort, icon, content):
    return TEMPLATE_ANNOTATION.substitute(
        sort = sort,
        icon = icon,
        content = content
    )

def render_proof(proof_state, title, content, lines_count, code, anchor = "", language="en", default_language="en", theorem_id="", statement="", source=""):
    statement_divider = (
        f'<h3 class="statement-proof-divider">{html.escape(tr("statement.proof", language))}</h3>'
        if statement.strip() else ""
    )
    return TEMPLATE_PROOF.substitute(
        proof_state = proof_state,
        title = html.escape(title),
        content = indent_markup(content, "        "),
        statement = statement,
        statement_divider = statement_divider,
        lines_count = lines_count,
        code = code,
        source = html.escape(source, quote=True),
        anchor = html.escape(anchor, quote = True),
        theorem_id = html.escape(theorem_id, quote=True),
        language = language,
        hidden = "" if language == default_language else "hidden",
        source_title = tr("proof.source_title", language),
        lines_label = tr("proof.lines", language),
        back_title = tr("proof.back_title", language),
        copy_label = tr("proof.copy_source", language),
        source_label = code_label_markup("lean"),
        statement_label = html.escape(tr("statement.label", language), quote=True),
    )

def render_page(title, contents, index_href, navigation = "", default_language="en", interactions=None,
                project_id="", project_url="", asset_root=None, verso_data=None, declaration_search=None):
    languages = active_languages()
    language = normalize_language(default_language, languages)
    index_path = Path(index_href)
    project_base_url = index_path.parent.as_posix().rstrip("/") + "/" if index_path.parent.as_posix() != "." else "./"
    expression_keys = [key for key in TRANSLATIONS["en"] if key.startswith("expression.")]
    interaction_data = ""
    if interactions is not None:
        contents = interactions.uniquify(contents)
        interactions.retain_visible(contents)
        interaction_payload = interactions.as_dict()
        interaction_payload["ui"] = {
            lang: {key.removeprefix("expression."): tr(key, lang)
                   for key in expression_keys}
            for lang in languages
        }
        payload = json.dumps(interaction_payload, ensure_ascii=False, separators=(",", ":"))
        payload = payload.replace("<", "\\u003c").replace(">", "\\u003e").replace("&", "\\u0026")
        interaction_data = f'<script type="application/json" id="ps-expression-data">{payload}</script>'
        contents = re.sub(r"\[\[PS4HTML-(ROOT|ENDROOT)-(r[0-9]+)\]\]", lambda match: (
            f'<span data-ps-render-root="{match[2]}">' if match[1] == "ROOT" else "</span>"
        ) if match[2] in interactions.render_roots else match[0], contents)
        contents = interactions.materialize_text(contents)
    expression_ui = {
        lang: {key.removeprefix("expression."): tr(key, lang)
               for key in expression_keys}
        for lang in languages
    }
    expression_ui_data = json.dumps(expression_ui, ensure_ascii=False, separators=(",", ":"))
    expression_ui_data = expression_ui_data.replace("<", "\\u003c").replace(">", "\\u003e").replace("&", "\\u0026")
    return TEMPLATE_PAGE.substitute(
        asset_root = html.escape(asset_root or project_base_url + "assets/", quote=True),
        title = html.escape(title),
        index_href = html.escape(index_href, quote = True),
        navigation = indent_markup(navigation, "        "),
        contents = indent_markup(contents, "    "),
        default_language = default_language,
        html_language = "zh-CN" if language == "zh" else html.escape(language, quote=True),
        project_base_url = html.escape(project_base_url, quote=True),
        package_base_url = html.escape((asset_root or project_base_url + "assets/").removesuffix("assets/"), quote=True),
        project_id = html.escape(project_id, quote=True),
        project_url = html.escape(project_url if isinstance(project_url, str) else "", quote=True),
        declaration_search_enabled = "true" if (declaration_search or {}).get("enabled") else "false",
        declaration_search_url = html.escape((declaration_search or {}).get("url", ""), quote=True),
        mobile_title = tr("page.mobile_title", language),
        mobile_desc = tr("page.mobile_desc", language),
        resize_sidebar = tr("page.resize_sidebar", language),
        interaction_data = interaction_data,
        expression_ui_data = expression_ui_data,
        verso_data = json.dumps(verso_data or {}, ensure_ascii=False, separators=(",", ":")).replace("<", "\\u003c").replace(">", "\\u003e").replace("&", "\\u0026"),
        declaration_search_dialog = _render_declaration_search_dialog(language, (declaration_search or {}).get("enabled", False)),
        share_dialog = _render_share_dialog(language),
    )


def _search_label(key, language, *, tag="span", attributes=""):
    return (f'<{tag}{attributes} data-search-zh="{html.escape(tr(key, "zh"), quote=True)}" '
            f'data-search-en="{html.escape(tr(key, "en"), quote=True)}">'
            f'{html.escape(tr(key, language))}</{tag}>')


def _render_declaration_search_dialog(language, enabled):
    title = _search_label("search.title", language, tag="h2", attributes=' id="declaration-search-title"')
    close = _search_label("search.close", language, tag="span")
    placeholder_zh = html.escape(tr("search.placeholder", "zh"), quote=True)
    placeholder_en = html.escape(tr("search.placeholder", "en"), quote=True)
    disabled = "" if enabled else " disabled"
    return f'''<dialog id="declaration-search-dialog" class="declaration-search-dialog" aria-labelledby="declaration-search-title"
  data-search-enabled="{"true" if enabled else "false"}"
  data-search-title-zh="{html.escape(tr("search.title", "zh"), quote=True)}" data-search-title-en="{html.escape(tr("search.title", "en"), quote=True)}"
  data-search-close-zh="{html.escape(tr("search.close", "zh"), quote=True)}" data-search-close-en="{html.escape(tr("search.close", "en"), quote=True)}"
  data-search-loading-zh="{html.escape(tr("search.loading", "zh"), quote=True)}" data-search-loading-en="{html.escape(tr("search.loading", "en"), quote=True)}"
  data-search-error-zh="{html.escape(tr("search.error", "zh"), quote=True)}" data-search-error-en="{html.escape(tr("search.error", "en"), quote=True)}"
  data-search-empty-zh="{html.escape(tr("search.no_results", "zh"), quote=True)}" data-search-empty-en="{html.escape(tr("search.no_results", "en"), quote=True)}"
  data-search-count-zh="{html.escape(tr("search.result_count", "zh", count="{count}"), quote=True)}" data-search-count-en="{html.escape(tr("search.result_count", "en", count="{count}"), quote=True)}"
  data-search-tags-zh="{html.escape(tr("search.tags", "zh"), quote=True)}" data-search-tags-en="{html.escape(tr("search.tags", "en"), quote=True)}">
  <div class="declaration-search-heading">
    {title}
    <button type="button" class="declaration-search-close" data-declaration-search-close aria-label="{html.escape(tr("search.close", language), quote=True)}" title="{html.escape(tr("search.close", language), quote=True)}"><i class="codicon codicon-close" aria-hidden="true"></i><span class="declaration-search-close-label">{close}</span></button>
  </div>
  <form class="declaration-search-form">
    <input type="search" id="declaration-search-input" data-declaration-search-input aria-label="{html.escape(tr("search.placeholder", language), quote=True)}" placeholder="{placeholder_zh if language == "zh" else placeholder_en}" data-search-placeholder-zh="{placeholder_zh}" data-search-placeholder-en="{placeholder_en}" autocomplete="off"{disabled}>
  </form>
  <div class="declaration-search-status" role="status" aria-live="polite" data-declaration-search-status></div>
  <div class="declaration-search-results" data-declaration-search-results></div>
</dialog>'''


def _share_label(key, language, *, tag="span", attributes=""):
    return (f'<{tag}{attributes} data-share-zh="{html.escape(tr(key, "zh"), quote=True)}" '
            f'data-share-en="{html.escape(tr(key, "en"), quote=True)}">'
            f'{html.escape(tr(key, language))}</{tag}>')


def _render_share_dialog(language):
    title = _share_label("share.title", language, tag="h2", attributes=' id="share-dialog-title"')
    description = _share_label("share.description", language, tag="p", attributes=' id="share-dialog-description" class="share-dialog-description"')
    local = _share_label("share.local", language)
    public = _share_label("share.public", language)
    local_hint = _share_label("share.local_unavailable", language, attributes=' class="share-unavailable" data-share-hint="local" hidden')
    public_hint = _share_label("share.public_unavailable", language, attributes=' class="share-unavailable" data-share-hint="public" hidden')
    return f'''<dialog class="share-dialog" aria-labelledby="share-dialog-title" aria-describedby="share-dialog-description"
  data-local-unavailable-zh="{html.escape(tr('share.local_unavailable', 'zh'), quote=True)}" data-local-unavailable-en="{html.escape(tr('share.local_unavailable', 'en'), quote=True)}"
  data-public-unavailable-zh="{html.escape(tr('share.public_unavailable', 'zh'), quote=True)}" data-public-unavailable-en="{html.escape(tr('share.public_unavailable', 'en'), quote=True)}"
  data-copied-zh="{html.escape(tr('share.copied', 'zh'), quote=True)}" data-copied-en="{html.escape(tr('share.copied', 'en'), quote=True)}"
  data-failed-zh="{html.escape(tr('share.failed', 'zh'), quote=True)}" data-failed-en="{html.escape(tr('share.failed', 'en'), quote=True)}"
  data-close-zh="{html.escape(tr('share.close', 'zh'), quote=True)}" data-close-en="{html.escape(tr('share.close', 'en'), quote=True)}">
  <div class="share-dialog-heading">
    {title}
    <button class="share-dialog-close" type="button" data-share-close aria-label="{html.escape(tr('share.close', language), quote=True)}" title="{html.escape(tr('share.close', language), quote=True)}"><i class="codicon codicon-close" aria-hidden="true"></i></button>
  </div>
  {description}
  <div class="share-dialog-actions">
    <div><button type="button" data-share-copy="local"><i class="codicon codicon-desktop-download" aria-hidden="true"></i>{local}</button>{local_hint}</div>
    <div><button type="button" data-share-copy="public"><i class="codicon codicon-vm-connect" aria-hidden="true"></i>{public}</button>{public_hint}</div>
  </div>
  <p class="share-dialog-status" role="status" aria-live="polite" data-share-zh="" data-share-en=""></p>
</dialog>'''


DISPLAY_OPTION_COLORS = ("#2563eb", "#0ea5e9", "#14b8a6", "#22c55e", "#eab308", "#f97316",
                         "#ef4444", "#ec4899", "#8b5cf6", "#64748b", "#111827", "#ffffff")
DISPLAY_LABEL_ATTRIBUTES = ' class="display-option-label"'


def _display_text(key, language, *, tag="span", attributes=""):
    return (f'<{tag}{attributes} data-display-option-text="{html.escape(key, quote=True)}" '
            f'data-label-zh="{html.escape(tr(key, "zh"), quote=True)}" data-label-en="{html.escape(tr(key, "en"), quote=True)}">'
            f'{html.escape(tr(key, language))}</{tag}>')


def _render_display_options_dialog(language):
    title = _display_text("display_options.label", language, tag="h2", attributes=' id="display-options-title"')
    close = html.escape(tr("display_options.close", language), quote=True)
    switch_title = _display_text("display_options.group_switches", language, tag="h3", attributes=' class="display-options-group-title"')
    placeholder_title = _display_text("display_options.group_placeholders", language, tag="h3", attributes=' class="display-options-group-title"')
    note = _display_text("display_options.placeholder_note", language, tag="p", attributes=' class="display-options-note"')
    switches = (("wrappers", "display_options.wrappers"), ("betaReduce", "display_options.beta_reduce"))
    switch_rows = "".join(
        f'<button class="display-option-switch" type="button" role="switch" aria-checked="false" data-display-option="{option}">'
        f'{_display_text(key, language, attributes=DISPLAY_LABEL_ATTRIBUTES)}'
        '<span class="display-option-track" aria-hidden="true"><span class="display-option-thumb"></span></span></button>'
        for option, key in switches
    )
    badge = _display_text("display_options.placeholder_badge", language, attributes=' class="display-option-badge"')

    def placeholder_label(key):
        return f'<div class="display-option-label-group">{_display_text(key, language, attributes=DISPLAY_LABEL_ATTRIBUTES)}{badge}</div>'

    def placeholder_row(key, control):
        return f'<div class="display-option-row">{placeholder_label(key)}{control}</div>'

    layout_title = _display_text("display_options.group_layout", language, tag="h3", attributes=' class="display-options-group-title"')
    indent_label = html.escape(tr("display_options.proof_indent", language), quote=True)
    indent_control = (f'<span class="display-option-control">'
                      f'<input class="display-option-range" type="range" min="15" max="30" value="20" step="1" aria-label="{indent_label}" data-display-indent>'
                      '<output class="display-option-output">20</output></span>')
    indent_row = (f'<div class="display-option-row">'
                  f'{_display_text("display_options.proof_indent", language, attributes=DISPLAY_LABEL_ATTRIBUTES)}{indent_control}</div>')
    number_label = html.escape(tr("display_options.number", language), quote=True)
    color_label = html.escape(tr("display_options.color", language), quote=True)
    number_control = (f'<input class="display-option-number" type="number" min="1" max="99" step="1" value="12" '
                      f'aria-label="{number_label}" data-display-placeholder="number">')
    palette = []
    for index, color in enumerate(DISPLAY_OPTION_COLORS):
        selected = "true" if index == 0 else "false"
        palette.append(f'<button type="button" role="option" aria-selected="{selected}" aria-label="{color}" title="{color}" '
                       f'data-display-color="{color}" style="--swatch: {color}"></button>')
    color_item = (f'<div class="display-option-color" data-display-placeholder="color">'
                  f'<div class="display-option-row">{placeholder_label("display_options.color")}'
                  f'<button class="display-option-swatch" type="button" aria-haspopup="listbox" aria-expanded="false" '
                  f'aria-label="{color_label}" style="--swatch: {DISPLAY_OPTION_COLORS[0]}"></button></div>'
                  f'<div class="display-option-palette" role="listbox" aria-label="{color_label}" hidden>{"".join(palette)}</div>'
                  '</div>')
    return f'''<dialog id="display-options-dialog" class="display-options-dialog" aria-labelledby="display-options-title">
  <div class="display-options-dialog-content">
    <div class="display-options-dialog-heading">
      {title}
      <button class="display-options-dialog-close" type="button" aria-label="{close}" title="{close}"><i class="codicon codicon-close" aria-hidden="true"></i></button>
    </div>
    {switch_title}
    <div class="display-options-group">{switch_rows}</div>
    {layout_title}
    <div class="display-options-group">{indent_row}</div>
    {placeholder_title}
    {note}
    <div class="display-options-group">
      {placeholder_row("display_options.number", number_control)}
      {color_item}
    </div>
  </div>
</dialog>'''


def render_index(pages, default_language="en", module_contents="", theorem_navigation="", project_info=None,
                 project_id="", asset_root=None, package_home_href=None, verso_data=None, declaration_search=None):
    roots = sorted({page.module.split(".")[0] for page in pages})
    root_module = roots[0] if len(roots) == 1 else None
    items = _render_project_index_tree(pages, root_module)
    project_info = project_info or {}
    title = project_info.get("title") or "Lean Modules"
    authors = " · ".join(project_info.get("authors", []))
    description = project_info.get("description", "")
    metadata = " · ".join(value for value in (authors, project_info.get("year", "")) if value)
    project = f'''<header class="project-header">
  <h1>{html.escape(title)}</h1>
  {f'<p class="project-metadata">{html.escape(metadata)}</p>' if metadata else ''}
  {f'<p class="project-abstract">{html.escape(description)}</p>' if description else ''}
</header>'''
    contents = f'{project}{module_contents}<ul class="module-index-tree">{items}</ul>'
    navigation = render_module_navigation(
        pages, Path("index.html"), root_module, package_home_href or "index.html",
        default_language, theorem_navigation, project_info, package_home=package_home_href is not None,
        declaration_search=declaration_search
    )
    return render_page(title, contents, "index.html", navigation, default_language,
                        project_id=project_id, project_url=project_info.get("url", ""), asset_root=asset_root,
                        verso_data=verso_data, declaration_search=declaration_search)


def _render_project_index_tree(pages, root_module):
    tree = {}
    root_parts = root_module.split(".") if root_module else []
    for page in pages:
        parts = page.module.split(".")
        if page.module == root_module:
            continue
        relative = parts[len(root_parts):] if root_module and parts[:len(root_parts)] == root_parts else parts
        nodes = tree
        for part in relative:
            node = nodes.setdefault(part, {"page": None, "children": {}})
            nodes = node["children"]
        node["page"] = page

    return _render_project_index_nodes(tree, Path("."), root_parts)


def _render_project_index_nodes(nodes, current_dir, prefix):
    items = []
    for name, node in sorted(nodes.items()):
        path = (*prefix, name)
        page = node["page"]
        output_path = page.published_path if page is not None else _module_output_path(path)
        href = quote_url_path(os.path.relpath(output_path, current_dir))
        label = (
            f'<a class="module-tree-node" href="{html.escape(href, quote=True)}">'
            f'<span class="module-tree-node-mark" aria-hidden="true"></span>{html.escape(name)}</a>'
        )
        children = _render_project_index_nodes(node["children"], current_dir, path)
        child_list = f'<ul>{children}</ul>' if children else ""
        items.append(f'<li>{label}{child_list}</li>')
    return "".join(items)


def render_module_navigation(pages, current_output: Path, current_module: str | None, index_href: str, language="en", theorem_navigation="", project_info=None, extra_nodes="", package_home=False, declaration_search=None):
    tree = {}
    for page in pages:
        children = tree
        for part in page.module.split("."):
            node = children.setdefault(part, {"page": None, "children": {}})
            children = node["children"]
        node["page"] = page

    current_parts = tuple(current_module.split(".")) if current_module else ()
    current_dir = current_output.parent
    if not current_parts:
        tree_html = _render_module_level(tree, current_dir, None, ())
    else:
        parent_path = current_parts[:-1]
        parent_children = tree
        parent_node = None
        for part in parent_path:
            parent_node = parent_children[part]
            parent_children = parent_node["children"]

        if not parent_path:
            tree_html = _render_context_siblings(tree, current_dir, current_parts, ())
        else:
            parent_name = parent_path[-1]
            parent_page = parent_node["page"]
            parent_output = parent_page.published_path if parent_page is not None else _module_output_path(parent_path)
            parent_href = quote_url_path(os.path.relpath(parent_output, current_dir))
            parent_label = (
                f'<a class="module-tree-parent" href="{html.escape(parent_href, quote = True)}">'
                f'<span class="module-tree-node-mark" aria-hidden="true"></span>{html.escape(parent_name)}</a>'
            )
            siblings = _render_context_siblings(parent_children, current_dir, current_parts, parent_path)
            tree_html = f'<li class="module-tree-root">{parent_label}<ul>{siblings}</ul></li>'

    project_info = project_info or {}
    project_title = str(project_info.get("title") or "PS4HTML")
    path_prefix = "/".join(current_parts[:-2])
    if path_prefix:
        path_prefix += "/"
    path_html = f'''<div class="module-path-row">
      <div class="module-path-prefix" aria-hidden="true">{html.escape(path_prefix)}</div>
      <a class="module-home-button" href="{html.escape(index_href, quote=True)}"{' data-ps-package-home' if package_home else ''} aria-label="{html.escape(tr("page.project_home", language), quote=True)}" title="{html.escape(tr("page.project_home", language), quote=True)}">
        <i class="codicon codicon-home" aria-hidden="true"></i>
      </a>
    </div>'''
    # The package's library list is filled in at publication time, when the
    # complete set of published libraries is known under the build lock.
    library_boundary = current_parts[0] if current_parts and len(current_parts) <= 2 else None
    before = f'<!-- ps4html-libraries-before:{html.escape(library_boundary)} -->' if library_boundary else ""
    after = f'<!-- ps4html-libraries-after:{html.escape(library_boundary)} -->' if library_boundary else ""
    declaration_search = declaration_search or {}
    search_enabled = "true" if declaration_search.get("enabled") else "false"
    search_url = html.escape(declaration_search.get("url", ""), quote=True)
    search_title = tr("search.title", language) if declaration_search.get("enabled") else tr("search.disabled", language)
    search_disabled = "" if declaration_search.get("enabled") else " disabled"
    language_buttons = "\n        ".join(
        f'<button type="button" role="menuitemradio" data-language="{html.escape(lang, quote=True)}">'
        f'<span class="language-node-mark" aria-hidden="true"></span>{html.escape(language_display_name(lang))}</button>'
        for lang in active_languages()
    )
    return f'''<aside class="module-sidebar" aria-label="{html.escape(tr("page.module_directory", language), quote=True)}" data-declaration-search-enabled="{search_enabled}" data-declaration-search-url="{search_url}">
  <div class="module-sidebar-inner">
    <div class="module-sidebar-heading">
      <span>{html.escape(project_title)}</span>
    </div>
    <div class="sidebar-display-controls">
    <button class="declaration-search-button" type="button" data-declaration-search-open aria-haspopup="dialog" aria-controls="declaration-search-dialog" aria-expanded="false" aria-label="{html.escape(search_title, quote=True)}" title="{html.escape(search_title, quote=True)}"{search_disabled}>
      <i class="codicon codicon-search" aria-hidden="true"></i>
    </button>
    <div class="language-switcher">
      <button class="language-button" type="button" aria-haspopup="true" aria-expanded="false" title="{html.escape(tr("language.switch", language), quote=True)}">
        <i class="codicon codicon-globe" aria-hidden="true"></i>
      </button>
      <div class="language-menu" role="menu">
        {language_buttons}
      </div>
    </div>
    <button class="display-options-button" type="button" aria-haspopup="dialog" aria-controls="display-options-dialog" aria-expanded="false" aria-label="{html.escape(tr("display_options.label", language), quote=True)}" title="{html.escape(tr("display_options.label", language), quote=True)}">
      <i class="codicon codicon-settings" aria-hidden="true"></i>
    </button>
    <button class="share-button" type="button" data-share-open aria-haspopup="dialog" aria-label="{html.escape(tr('share.title', language), quote=True)}" title="{html.escape(tr('share.title', language), quote=True)}">
      <i class="codicon codicon-share" aria-hidden="true"></i>
    </button>
    </div>
    {_render_display_options_dialog(language)}
    {path_html}
    <nav class="module-directory-scroll" aria-label="{html.escape(tr("page.nearby_modules", language), quote=True)}">
      <ul class="module-context-tree">{before}{tree_html}{after}{extra_nodes}</ul>
    </nav>
    {theorem_navigation}
  </div>
</aside>'''


def render_package_index(package, libraries, default_language="en", project_info=None):
    """Render the package landing page with the same layout as library indexes."""
    language = normalize_language(default_language)
    project_info = project_info or {"title": package}
    title = project_info.get("title") or package
    authors = " · ".join(project_info.get("authors", []))
    metadata = " · ".join(value for value in (authors, project_info.get("year", "")) if value)
    description = project_info.get("description", "")
    nodes = "".join(
        f'<li><a class="module-tree-node" href="{html.escape(quote_url_path(name) + "/index.html", quote=True)}">'
        f'<span class="module-tree-node-mark" aria-hidden="true"></span>{html.escape(name)}</a></li>'
        for name in sorted(libraries)
    )
    metadata_html = f'<p class="project-metadata">{html.escape(metadata)}</p>' if metadata else ""
    description_html = f'<p class="project-abstract">{html.escape(description)}</p>' if description else ""
    contents = (f'<header class="project-header"><h1>{html.escape(title)}</h1>'
                f'{metadata_html}{description_html}'
                '</header>'
                f'<ul class="module-index-tree">'
                + "".join(f'<li><a class="module-tree-node" href="{html.escape(quote_url_path(name) + "/index.html", quote=True)}">'
                          f'<span class="module-tree-node-mark" aria-hidden="true"></span>{html.escape(name)}</a></li>'
                          for name in sorted(libraries)) + '</ul>')
    navigation = render_module_navigation([], Path("index.html"), None, "index.html", language,
                                           project_info=project_info, extra_nodes=nodes, package_home=True)
    return render_page(title, contents, "index.html", navigation, language,
                       project_id=package, project_url=project_info.get("base_url", ""))


def _render_context_siblings(nodes, current_dir: Path, current_parts, parent_path):
    items = []
    for name, node in sorted(nodes.items()):
        path = parent_path + (name,)
        page = node["page"]
        children = node["children"]
        is_current = tuple(current_parts) == path
        label = _module_tree_label(name, page, current_dir, is_current, path)
        descendants = _render_module_level(children, current_dir, None, path) if is_current else ""
        child_list = f'<ul>{descendants}</ul>' if descendants else ""
        current_class = " class=\"is-current-branch\"" if is_current else ""
        items.append(f'<li{current_class}>{label}{child_list}</li>')
    return "".join(items)


def _render_module_level(nodes, current_dir: Path, current_module, prefix):
    items = []
    for name, node in sorted(nodes.items()):
        path = prefix + (name,)
        is_current = current_module == ".".join(path)
        label = _module_tree_label(name, node["page"], current_dir, is_current, path)
        items.append(f'<li>{label}</li>')
    return "".join(items)


def _module_tree_label(name, page, current_dir: Path, is_current: bool, path):
    classes = "module-tree-node is-current" if is_current else "module-tree-node"
    current_attr = ' aria-current="page"' if is_current else ""
    mark = '<span class="module-tree-node-mark" aria-hidden="true"></span>'
    href = quote_url_path(os.path.relpath(page.published_path if page is not None else _module_output_path(path), current_dir))
    return f'<a class="{classes}" href="{html.escape(href, quote = True)}"{current_attr}>{mark}{html.escape(name)}</a>'


def _module_output_path(parts) -> Path:
    if len(parts) == 1:
        return Path("index.html")
    return Path(*parts[:-1]) / f"{parts[-1]}.html"


class ProofEngine:

    def __init__(self, data, language="en", project_root: Path | None = None,
                 expression_resolver=None, resource_loader=None, resource_stack=(), rules=None,
                 lean2tex_config: EffectiveConfiguration | None = None, step_rules=None, stage_renderer=None):
        self.data = data
        self.language = normalize_language(language)
        self.project_root = project_root
        self.expression_resolver = expression_resolver
        self.resource_loader = resource_loader
        # Called as stage_renderer(label, language) -> (html, diagnostics) for `stage` steps.
        self.stage_renderer = stage_renderer
        self.resource_stack = tuple(resource_stack)
        self.rules = rules or {}
        self.materialized = rules is not None
        self.step_rules = step_rules
        self._structural_parent = ("proof",)
        self._structural_step = None
        self.current_rule = None
        # The page supplies frozen module Info; direct callers may pass an
        # empty configuration when no Lean export tree is involved.
        self.renderer = Expr2TeX.from_config(lean2tex_config) if lean2tex_config is not None else Expr2TeX()
        self.renderer.language_panel = self.language
        self.diagnostics = []

    def tex(self, node):
        """Render only an expression occurrence admitted by the owner manifest."""
        if isinstance(node, Expression):
            result = self.renderer.render(node, language=self.language)
            self.diagnostics.extend(self.renderer.diagnostics_dict())
            return result
        if isinstance(node, (dict, list)):
            raise ValueError("Rendering expression requires a registered expression occurrence")
        if node is None:
            return ""
        return html.escape(str(node))

    def render_relation(self, relation):
        """Render a calc connector as formula math or escaped literal text."""
        if not isinstance(relation, Expression):
            raise ValueError("Calc relation requires a registered expression occurrence")
        rendered = self.renderer.render_relation(relation)
        self.diagnostics.extend(self.renderer.diagnostics_dict())
        if rendered is None:
            return html.escape(self.tex(relation))
        if rendered.mode == "formula":
            return f'${html.escape(rendered.text)}$'
        return f'<span class="proof-text-literal">{html.escape(rendered.text)}</span>'

    def text(self, key, **values):
        return tr(key, self.language, **values)

    def render(self, steps, path=(), binding_parent=None):
        steps = proof_steps(steps)
        previous_parent, previous_step, previous_rule = self._structural_parent, self._structural_step, self.current_rule
        if binding_parent is not None:
            self._structural_parent = binding_parent
        token = _CURRENT_LANGUAGE.set(self.language)
        html_blocks = []
        try:
            for index, step in enumerate(steps):
                rule_id = step.get(RULE_ID_FIELD)
                self._structural_step = self._structural_parent + (index,)
                rule = self.step_rules.get(self._structural_step) if self.step_rules is not None else self.rules.get(rule_id)
                self.current_rule = rule
                if rule is not None:
                    from PS4HTML.render_rules import render_rule
                    rendered = render_rule(rule, step, self, path, index)
                    if rendered:
                        html_blocks.append(rendered)
                    continue

                raise ValueError(f"No rendering rule for recorded ID {rule_id!r}")
        finally:
            self._structural_parent, self._structural_step, self.current_rule = previous_parent, previous_step, previous_rule
            _CURRENT_LANGUAGE.reset(token)

        return "\n".join(html_blocks)

    def render_branch(self, steps, branch_index, path):
        return self.render(steps, path, binding_parent=self._structural_step + (BRANCHES_FIELD, branch_index, "proof"))

    def resolve(self, value, path=None):
        if self.expression_resolver is None:
            return value
        return self.expression_resolver.resolve(value, path=path)

    def make(self, title, lines_count, code, anchor = "", state = None, language=None, default_language="en", theorem_id="", statement=None, source=""):
        previous_language = self.language
        if language is not None:
            self.language = normalize_language(language)
        try:
            from PS4HTML.statement import render_statement
            statement_html = render_statement(statement, self) if statement is not None else ""
            content = self.render(self.data)
        finally:
            self.language = previous_language

        state = PASS if state is None else state
        if state == PASS:
            proof_state = '<sup class="proof-status pass"><i class="codicon codicon-check-all"></i></sup>'
        elif state == SORRY:
            proof_state = '<sup class="proof-status sorry"><i class="codicon codicon-warning"></i></sup>'
        elif state == ERROR:
            proof_state = '<sup class="proof-status error"><i class="codicon codicon-error"></i></sup>'

        return render_proof(
            proof_state = proof_state,
            title = title,
            content = content,
            lines_count = lines_count,
            code = code,
            source = source,
            anchor = anchor,
            language = normalize_language(language or previous_language),
            default_language = normalize_language(default_language),
            theorem_id = theorem_id,
            statement = statement_html,
        )
