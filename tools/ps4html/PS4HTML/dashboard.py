"""Static state comparison and recorded fields for ordinary script steps."""

import html

from PS4HTML.schema import Expression
from PS4HTML.recording import render_value
from PS4HTML.i18n import tr
from PS4HTML.statement import render_condition_item, render_parameter_item


CONTEXT_FIELDS = ("$context_before", "$context_after")
GOAL_FIELDS = ("$target_before", "$target_after")


def _context_value(step, before, proof):
    field = CONTEXT_FIELDS[0 if before else 1]
    value = step.get(field)
    if value is None:
        return None
    # Resolve every theorem-shaped expression leaf with its owner-relative
    # path, just as render_statement does for the top-level statement.
    return proof.resolve(value, path=proof._structural_step + (field,))


def validate_dashboard(step, board, resolver=None, path=None):
    """Check optional structured context data and recorded board expressions."""
    if resolver is not None:
        path = resolver.path_of(step, path)
        if path is None:
            raise ValueError("Dashboard validation requires a step path")
    for field in CONTEXT_FIELDS:
        if field not in step:
            continue
        context = step[field]
        if not isinstance(context, dict) or set(context) != {"parameters", "conditions"}:
            raise ValueError("Invalid dashboard context")
        if not isinstance(context["parameters"], list) or not isinstance(context["conditions"], list):
            raise ValueError("Invalid dashboard context")
        for parameter in context["parameters"]:
            if not isinstance(parameter, dict) or set(parameter) != {"variable", "type", "instance"} or \
                    type(parameter["instance"]) is not bool:
                raise ValueError("Invalid dashboard context parameter")
            for key in ("variable", "type"):
                if not isinstance(parameter[key], dict) or set(parameter[key]) != {"$ref"}:
                    raise ValueError("Invalid dashboard context parameter expression")
        for condition in context["conditions"]:
            if not isinstance(condition, dict) or set(condition) != {"$ref"}:
                raise ValueError("Invalid dashboard context condition")
        if resolver is not None:
            root = path + (field,)
            for index, parameter in enumerate(context["parameters"]):
                resolver.require_root(root + ("parameters", index, "variable"), parameter["variable"])
                resolver.require_root(root + ("parameters", index, "type"), parameter["type"])
            for index, condition in enumerate(context["conditions"]):
                resolver.require_root(root + ("conditions", index), condition)
    for field in GOAL_FIELDS:
        if field in step and step[field]["kind"] != "expr" and step[field] != {"kind": "plain", "value": "completed"}:
            raise ValueError("Dashboard goal must be an expression or completed")


def _reference(value, resolver):
    if value is None:
        return None
    return resolver.reference(value) if resolver is not None else value.reference if isinstance(value, Expression) else value["$ref"]


def _same_expression(left, right, resolver):
    if left is None or right is None:
        return left is None and right is None
    first, second = _reference(left, resolver), _reference(right, resolver)
    if resolver is None or first == second:
        return first == second
    def equal(a, b):
        if isinstance(a, dict) and set(a) == {"$ref"} and isinstance(b, dict) and set(b) == {"$ref"}:
            return equal(resolver.expressions[a["$ref"]], resolver.expressions[b["$ref"]])
        if isinstance(a, dict) and isinstance(b, dict):
            return set(a) == set(b) and all(equal(a[key], b[key]) for key in a)
        if isinstance(a, list) and isinstance(b, list):
            return len(a) == len(b) and all(equal(x, y) for x, y in zip(a, b))
        return type(a) is type(b) and a == b
    return equal(resolver.expressions[first], resolver.expressions[second])


def _parameter_same(left, right, resolver):
    """Parameters retain their free-variable identity even when their type changes."""
    return _same_expression(left["variable"], right["variable"], resolver)


def _context_entries(context):
    if context is None:
        return []
    return ([ ("parameter", parameter) for parameter in context["parameters"] ] +
            [ ("condition", condition) for condition in context["conditions"] ])


def _align_entries(before, after, resolver):
    """Align snapshots without exposing local Lean names.

    Parameters are matched by their captured free variable. Conditions have no
    retained local identity and are therefore paired by source position. This
    preserves the old two-column row structure while still allowing an
    insertion or removal to receive its own marker.
    """
    before_parameters = [item for kind, item in _context_entries(before) if kind == "parameter"]
    after_parameters = [item for kind, item in _context_entries(after) if kind == "parameter"]
    before_conditions = [item for kind, item in _context_entries(before) if kind == "condition"]
    after_conditions = [item for kind, item in _context_entries(after) if kind == "condition"]

    pairs = []
    used = set()
    for item in before_parameters:
        match = next((index for index, candidate in enumerate(after_parameters)
                      if index not in used and _parameter_same(item, candidate, resolver)), None)
        if match is None:
            pairs.append((("parameter", item), None))
        else:
            used.add(match)
            pairs.append((("parameter", item), ("parameter", after_parameters[match])))
    pairs.extend((None, ("parameter", item)) for index, item in enumerate(after_parameters) if index not in used)

    # Conditions intentionally have no local-name identity. Keep their source
    # order and align the two arrays by position, preserving the old
    # horizontal before/after comparison.
    for index in range(max(len(before_conditions), len(after_conditions))):
        pairs.append((
            ("condition", before_conditions[index]) if index < len(before_conditions) else None,
            ("condition", after_conditions[index]) if index < len(after_conditions) else None,
        ))
    return pairs


def _context_item(entry, proof):
    if entry is None:
        return None
    kind, value = entry
    if kind == "parameter":
        return render_parameter_item(value, proof)
    return render_condition_item(value, proof)


def _parameter_item(entry, proof, before, changed):
    rendered = _context_item(entry, proof)
    if not changed:
        return rendered
    marker = (f'<span class="proof-dashboard-marker {"removed" if before else "added"}" '
              f'aria-label="{tr("dashboard.removed" if before else "dashboard.added", proof.language)}">'
              f'{"－" if before else "＋"}</span>')
    return rendered.replace(
        '<span class="statement-parameter-item">',
        f'<span class="statement-parameter-item proof-dashboard-parameter-changed">{marker}',
        1)


def _parameter_cell(entries, proof, before):
    if not entries:
        return '<div class="proof-dashboard-context-row proof-dashboard-blank" role="cell" aria-hidden="true"></div>'
    return (f'<div class="proof-dashboard-context-row proof-dashboard-parameters" role="cell">'
            f'{"".join(_parameter_item(entry, proof, before, changed) for entry, changed in entries)}</div>')


def _context_row(left, right, proof, compare):
    changed = compare and (left is None or right is None or
                           left[0] != right[0] or
                           (left[0] == "parameter" and not _parameter_same(left[1], right[1], proof.expression_resolver)) or
                           (left[0] == "condition" and not _same_expression(left[1], right[1], proof.expression_resolver)))

    def cell(entry, before):
        if entry is None:
            return '<div class="proof-dashboard-context-row proof-dashboard-blank" role="cell" aria-hidden="true"></div>'
        marker = (f'<span class="proof-dashboard-marker {"removed" if before else "added"}" '
                  f'aria-label="{tr("dashboard.removed" if before else "dashboard.added", proof.language)}">'
                  f'{"－" if before else "＋"}</span>' if changed else
                  '<span class="proof-dashboard-marker" aria-hidden="true"></span>')
        return (f'<div class="proof-dashboard-context-row" role="cell">{marker}'
                f'{_context_item(entry, proof)}</div>')

    return cell(left, True), cell(right, False)


def _goal(step, proof, before):
    goal_key = GOAL_FIELDS[0 if before else 1]
    goal = step.get(goal_key)
    if goal is None:
        text = f'<span class="proof-dashboard-goal-mark">—</span>{proof.text("dashboard.unrecorded")}'
    elif goal == {"kind": "plain", "value": "completed"}:
        text = (f'<span class="proof-dashboard-goal-mark proof-dashboard-complete">'
                f'<i class="codicon codicon-check" aria-hidden="true"></i></span>'
                f'{proof.text("dashboard.completed")}')
    else:
        text = '<span class="proof-dashboard-goal-mark">⊢</span>' + render_value(
            goal, proof, proof._structural_step + (goal_key,), display="always")
    return f'<div class="proof-dashboard-goal" role="cell">{text}</div>'


def render_dashboard(step, board, proof):
    """Render a static before/after panel, retaining one aligned row per item."""
    rows = ['<div class="proof-dashboard-heading" role="row">' + "".join(
        f'<h3 role="columnheader">{tr(key, proof.language)}</h3>'
        for key in ("dashboard.before", "dashboard.after")) + '</div>']
    before = _context_value(step, True, proof)
    after = _context_value(step, False, proof)
    compare = before is not None and after is not None
    pairs = _align_entries(before, after, proof.expression_resolver)
    parameter_pairs = []
    for left, right in pairs:
        if ((left is not None and left[0] == "parameter") or
                (right is not None and right[0] == "parameter")):
            changed = compare and (left is None or right is None or
                                   not _parameter_same(left[1], right[1], proof.expression_resolver))
            parameter_pairs.append((left, right, changed))
            continue
        cells = _context_row(left, right, proof, compare)
        rows.append('<div class="proof-dashboard-pair" role="row">' +
                    ''.join(cells) + '</div>')
    if parameter_pairs:
        rows.insert(1, '<div class="proof-dashboard-pair" role="row">' +
                    _parameter_cell([(left, changed) for left, right, changed in parameter_pairs if left is not None], proof, True) +
                    _parameter_cell([(right, changed) for left, right, changed in parameter_pairs if right is not None], proof, False) +
                    '</div>')
    rows.append('<div class="proof-dashboard-pair proof-dashboard-goals" role="row">' +
                _goal(step, proof, True) + _goal(step, proof, False) + '</div>')
    result = '<div class="proof-dashboard"><div class="proof-dashboard-states" role="table">' + "".join(rows) + '</div>'
    if board:
        fields = []
        for item in board:
            key = item["value"]
            value = (render_value(step[key], proof, proof._structural_step + (key,), display="option")
                     if key in step else proof.text("dashboard.unrecorded"))
            fields.append(f'<div class="proof-dashboard-field"><span>{html.escape(item["name"])}</span><span>{value}</span></div>')
        result += '<div class="proof-dashboard-board">' + "".join(fields) + '</div>'
    return result + '</div>'
