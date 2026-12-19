"""Theorem statement bodies share the proof's renderer, allocator and hover scope."""

import html

from PS4HTML.display_style import delimited_html
from PS4HTML.i18n import tr


def render_statement(statement, engine):
    """Render a statement body; page templates provide the theorem-head wrapper."""
    if statement is None:
        raise ValueError("Missing reserved theorem statement; rebuild the proof")
    statement = engine.resolve(statement)
    parameters, conditions = render_context_parts(statement, engine)
    conclusion = html.escape(engine.tex(statement["conclusion"], display="always"))
    language = engine.language
    parameter_html = (f'<div class="statement-parameters" data-label="{html.escape(tr("statement.parameters", language), quote=True)}">'
                      + "".join(parameters) + '</div>') if parameters else ""
    condition_html = (f'<ul class="statement-conditions" data-label="{html.escape(tr("statement.conditions", language), quote=True)}" '
                      f'aria-label="{html.escape(tr("statement.condition_list", language), quote=True)}">'
                      + "".join(conditions) + '</ul>') if conditions else ""
    conclusion_html = (f'<div class="statement-conclusion" data-label="{html.escape(tr("statement.target", language), quote=True)}">'
                       f'<span class="ps-fit-viewport">'
                       f'<span class="ps-fit-content">{conclusion}</span></span></div>')
    return parameter_html + condition_html + conclusion_html


def render_context_parts(context, engine):
    """Render a theorem-shaped context without exposing Lean local names."""
    parameters = []
    instance_conditions = []
    for parameter in context["parameters"]:
        if parameter["instance"]:
            instance_conditions.append(render_condition_item(parameter["type"], engine))
            continue
        parameters.append(render_parameter_item(parameter, engine))
    conditions = instance_conditions + [render_condition_item(condition, engine)
                                        for condition in context["conditions"]]
    return parameters, conditions


def render_parameter_item(parameter, engine):
    """Render one parameter using the declaration parameter pipeline."""
    text = engine.renderer.render_parameter(
        parameter["variable"], parameter["type"], language=engine.language)
    engine.diagnostics.extend(engine.renderer.diagnostics_dict())
    return (f'<span class="statement-parameter-item"><span class="ps-fit-viewport"><span class="ps-fit-content">'
            f'{delimited_html(text)}</span></span></span>')


def render_condition_item(condition, engine):
    """Render one condition using the declaration expression pipeline."""
    text = engine.tex(condition, display="always")
    return (f'<li class="statement-condition-item"><span class="ps-fit-viewport"><span class="ps-fit-content">'
            f'{html.escape(text)}</span></span></li>')
