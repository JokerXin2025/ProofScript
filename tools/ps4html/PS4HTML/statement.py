"""Theorem statements share the proof's renderer, allocator and hover scope."""

import html


def render_statement(statement, engine, *, omit_proof_divider=False):
    if statement is None:
        raise ValueError("Missing reserved theorem statement; rebuild the proof")
    statement = engine.resolve(statement)
    parameters, conditions = render_context_parts(statement, engine)
    conclusion = html.escape(engine.tex(statement["conclusion"]))
    zh = engine.language == "zh"
    parameter_html = ('<div class="statement-parameters"><i class="statement-parameter-mark" aria-hidden="true"></i>'
                      + "".join(parameters) + '</div>') if parameters else ""
    condition_html = (f'<ul class="statement-conditions" aria-label="{"条件" if zh else "Conditions"}">'
                      + "".join(conditions) + '</ul>') if conditions else ""
    conclusion_html = (f'<div class="statement-conclusion"><span class="ps-fit-viewport">'
                       f'<span class="ps-fit-content">{conclusion}</span></span></div>')
    divider = "" if omit_proof_divider else f'<h3 class="statement-proof-divider">{"证明" if zh else "Proof"}</h3>'
    return (f'<div class="theorem-statement" data-language="{engine.language}" aria-label="{"定理表述" if zh else "Theorem statement"}">'
            + parameter_html + condition_html + conclusion_html + '</div>' + divider)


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
            f'{html.escape(text)}</span></span></span>')


def render_condition_item(condition, engine):
    """Render one condition using the declaration expression pipeline."""
    text = engine.tex(condition)
    return (f'<li class="statement-condition-item"><span class="ps-fit-viewport"><span class="ps-fit-content">'
            f'{html.escape(text)}</span></span></li>')
