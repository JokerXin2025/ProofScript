import html
import json
from string import Template

from PS4HTML.highlight import code_label_markup, highlight_code
from PS4HTML.i18n import tr
from PS4HTML.project import PS4HTMLError
from PS4HTML.schema import validate_computation_function


TEMPLATE = Template('''<section class="computation-component" data-computation data-renderer="$renderer" data-status="$status" data-bundle-id="$bundle_id">
  <header class="computation-header">$heading<p class="computation-status" data-computation-status>$status_text</p>$flip_button</header>
  <div class="proof-flip-inner">
    <div class="proof-flip-front">
      <div class="computation-fallback" data-computation-fallback>$fallback</div>
      <div class="computation-renderer" data-computation-renderer hidden></div>
      <script type="application/json" data-computation-value>$value</script>
    </div>$source_back
  </div>
</section>''')

SOURCE_BACK = Template('''<div class="proof-flip-back proof-source-card">
      <div class="code-block">$source_label
        <pre><code>$source</code></pre>
        <button class="code-copy" type="button" data-code-block="$copy_source" aria-label="$copy_label" title="$copy_label"><i class="codicon codicon-copy" aria-hidden="true"></i></button>
      </div>
    </div>''')


def validate_computation(value):
    """Validate computation provenance."""
    if not isinstance(value, dict):
        raise PS4HTMLError("Invalid computation component")
    return validate_computation_function(value.get("function"))


def render_computation(value, source=None, language="en"):
    validate_computation(value)
    execution = value.get("execution") if isinstance(value.get("execution"), dict) else {}
    status = execution.get("status")
    title = value.get("title") if isinstance(value.get("title"), str) else ""
    status_text = tr("computation.pending" if status == "pending" else "computation.ready" if status == "ready" else "computation.error", language)
    payload = value.get("payload")
    fallback = payload.get("fallback") if isinstance(payload, dict) else None
    if isinstance(fallback, dict):
        fallback = fallback.get("summary")
    if not isinstance(fallback, str):
        fallback = title or "Embedded computation"
    serialized = json.dumps(value, ensure_ascii=False, separators=(",", ":"))
    serialized = serialized.replace("&", "\\u0026").replace("<", "\\u003c").replace(">", "\\u003e")
    flip_button = source_back = ""
    if source is not None:
        source_title = html.escape(tr("proof.source_title", language), quote=True)
        back_title = html.escape(tr("proof.back_title", language), quote=True)
        flip_button = (f'<button class="flip-btn" type="button" title="{source_title}" '
                       f'data-front-title="{source_title}" data-back-title="{back_title}">'
                       '<i class="codicon codicon-file-code"></i></button>')
        source_back = SOURCE_BACK.substitute(
            source_label=code_label_markup("lean"),
            source=highlight_code(source, "lean", theme="light")[0],
            copy_source=html.escape(source, quote=True),
            copy_label=html.escape(tr("proof.copy_source", language), quote=True),
        )
    return TEMPLATE.substitute(
        renderer=html.escape(str(value.get("renderer", "")), quote=True),
        status=html.escape(str(status or "invalid"), quote=True),
        bundle_id=html.escape(str(execution.get("bundleId", "")), quote=True),
        heading=f"<h2>{html.escape(title)}</h2>" if title else "",
        status_text=html.escape(status_text),
        flip_button=flip_button,
        fallback=html.escape(str(fallback)),
        value=serialized,
        source_back=source_back,
    )
