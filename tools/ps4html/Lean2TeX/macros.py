"""Frozen declaration templates, aliases, and structural/language selection."""

from __future__ import annotations

from .model import DisplayTemplate, Macro, ParameterTemplate, TemplateInstruction, Unwrap, visible_node


MAX_PRECEDENCE = 1024


DISPLAY_KINDS = frozenset({"concept", "relation", "operator"})
BUILTIN_LABELS = frozenset({"$relation", "$prefix", "$infix", "$infixl", "$infixr", "$postfix"})
MODES = frozenset({"formula", "text"})
BINDER_INFOS = frozenset({"explicit", "implicit", "strictImplicit", "instance"})
OBSOLETE_FIELDS = frozenset({"concept_info", "relation_info", "operator_info", "wrapper_info", "alias_info"})


class MacroRegistry:
    def __init__(self):
        self.macros: dict[str, Macro] = {}
        self.aliases: dict[str, str] = {}
        self.unwraps: dict[str, Unwrap] = {}
        self.theorems: set[str] = set()

    def get(self, name: str) -> Macro | None:
        return self.macros.get(self.resolve_alias(name))

    def resolve_alias(self, name: str) -> str:
        return self.alias_chain(name)[-1]

    def alias_chain(self, name: str) -> tuple[str, ...]:
        seen: set[str] = set()
        current = name
        chain = [name]
        while current in self.aliases:
            if current in seen:
                raise ValueError(f"L2T007: alias cycle involving {current}")
            seen.add(current)
            current = self.aliases[current]
            chain.append(current)
        return tuple(chain)

    def add(self, macro: Macro) -> None:
        if macro.name in self.macros:
            raise ValueError(f"L2T005: duplicate macro {macro.name}")
        self.macros[macro.name] = macro

def _languages(language: str) -> tuple[str | None, ...]:
    return tuple(dict.fromkeys((language, None, "en")))


def accepts(template: DisplayTemplate, node) -> bool:
    """Whether a node supplies enough arguments and lambda layers for a template.

    Extra arguments are not rejected: the renderer applies the template to the
    required prefix and renders the remainder as an ordinary application.
    """
    if node is None:
        return not template.binder_requirements
    if len(node.children) < template.required_arguments:
        return False
    for index, required in template.binder_requirements.items():
        raw_index = template.argument_indices[index]
        child = visible_node(node.children[raw_index])
        for _ in range(required):
            if child.kind != "lambda" or len(child.children) != 3:
                return False
            child = visible_node(child.children[2])
    return True


def label_sequence(macro: Macro, moves: tuple[int, ...] = ()) -> tuple[str, ...]:
    """Labels in dynamic priority: valid move-to-front ordinals first, then declaration order."""
    labels: list[str] = []
    for ordinal in moves:
        if type(ordinal) is int and 0 <= ordinal < len(macro.templates):
            label = macro.templates[ordinal].label
            if label not in labels:
                labels.append(label)
    for template in macro.templates:
        if template.label not in labels:
            labels.append(template.label)
    return tuple(labels)


def choose_template(macro: Macro, node, language: str,
                    moves: tuple[int, ...] = ()) -> DisplayTemplate | None:
    """Try labels in dynamic order; each label tries current, neutral, then English."""
    templates = {template.identity: template for template in macro.templates}
    for label in label_sequence(macro, moves):
        for lang in _languages(language):
            template = templates.get((label, lang))
            if template is not None and accepts(template, node):
                return template
    return None


def native_binders(entry: dict) -> tuple[str, ...]:
    """Validate declaration facts without reconstructing them from template use."""
    arity = entry.get("arity")
    infos = entry.get("binder_infos")
    if (type(arity) is not int or arity < 0 or not isinstance(infos, list) or
            len(infos) != arity or any(not isinstance(info, str) or info not in BINDER_INFOS for info in infos)):
        raise ValueError(f"L2T002: invalid frozen native binders for {entry.get('name')}")
    return tuple(infos)


def macro_from_data(entry: dict) -> Macro:
    """Consume current frozen data, including instructions and per-template maps.

    Content is retained for inspection only. Python never recompiles selectors,
    infers template defaults, or accepts the old nested declaration format.
    """
    name = entry.get("name")
    kind = entry.get("kind")
    if (not isinstance(name, str) or not name or not isinstance(kind, str) or kind not in DISPLAY_KINDS or
            OBSOLETE_FIELDS.intersection(entry) or "argument_indices" in entry):
        raise ValueError(f"L2T008: invalid frozen declaration {name}")
    infos = native_binders(entry)
    raw_templates = entry.get("templates")
    if not isinstance(raw_templates, list):
        raise ValueError(f"L2T008: missing frozen templates for {name}")
    templates = tuple(_parse_template(name, raw, infos, ordinal)
                      for ordinal, raw in enumerate(raw_templates))
    keys = [template.identity for template in templates]
    if len(keys) != len(set(keys)):
        raise ValueError(f"L2T008: duplicate template label and language for {name}")
    return Macro(name, kind, len(infos), templates)


def _indices(value) -> bool:
    return isinstance(value, list) and all(type(index) is int and index >= 0 for index in value)


def _parse_template(name: str, raw: dict, infos: tuple[str, ...], ordinal: int) -> DisplayTemplate:
    fields = {"label", "lang", "mode", "content", "auto_arity", "absorbed_arguments",
               "precedence", "argument_indices", "instructions"}
    if not isinstance(raw, dict) or set(raw) != fields:
        raise ValueError(f"L2T008: incomplete or unknown frozen template fields for {name}")
    label, language, mode = raw["label"], raw["lang"], raw["mode"]
    if (not isinstance(label, str) or not label or any(ord(char) < 32 or ord(char) > 126 for char in label) or
            (label.startswith("$") and (label not in BUILTIN_LABELS or language is not None)) or
            (language is not None and (not isinstance(language, str) or not language)) or
            not isinstance(mode, str) or mode not in MODES or not isinstance(raw["content"], str) or not raw["content"] or
            type(raw["auto_arity"]) is not bool or type(raw["precedence"]) is not int or
             not 0 <= raw["precedence"] <= MAX_PRECEDENCE or
            type(raw["absorbed_arguments"]) is not int or raw["absorbed_arguments"] < 0):
        raise ValueError(f"L2T008: invalid frozen template for {name}")
    indices = raw["argument_indices"]
    expected = [i for i, info in enumerate(infos) if info == "explicit"] if raw["auto_arity"] else list(range(len(infos)))
    if not _indices(indices) or indices != expected:
        raise ValueError(f"L2T002: invalid frozen template argument_indices for {name}")
    if not isinstance(raw["instructions"], list) or not raw["instructions"]:
        raise ValueError(f"L2T004: missing frozen instructions for {name}")
    instructions = tuple(_parse_instruction(name, item, len(indices), mode) for item in raw["instructions"])
    requirements: dict[int, int] = {}

    def collect(items):
        for item in items:
            if item.kind == "mode_switch":
                collect(item.instructions)
            elif item.kind in ("binder", "body") and item.depth > 0:
                requirements[item.index] = max(requirements.get(item.index, 0), item.depth)

    collect(instructions)
    referenced = _referenced_slots(instructions)
    required = max(raw["absorbed_arguments"], max((indices[slot] + 1 for slot in referenced), default=0))
    return DisplayTemplate(label, mode, raw["content"], language, raw["precedence"],
                           raw["auto_arity"], tuple(indices), instructions, requirements,
                           ordinal, required)


def _referenced_slots(instructions) -> set[int]:
    """Template argument slots (positions in argument_indices) read by any instruction."""
    slots: set[int] = set()
    for item in instructions:
        if item.kind == "mode_switch":
            slots |= _referenced_slots(item.instructions)
        elif item.kind in ("argument", "binder", "body"):
            slots.add(item.index)
    return slots


def _parse_instruction(name, raw, arity, mode, allow_switch=True) -> TemplateInstruction:
    if isinstance(raw, dict):
        kind = raw.get("kind")
        if kind == "literal" and set(raw) == {"kind", "content"} and isinstance(raw["content"], str):
            return TemplateInstruction(kind, content=raw["content"])
        if (kind == "mode_switch" and allow_switch and set(raw) == {"kind", "mode", "instructions"}
                and raw["mode"] == ("text" if mode == "formula" else "formula")
                and isinstance(raw["instructions"], list) and raw["instructions"]):
            return TemplateInstruction(kind, mode=raw["mode"], instructions=tuple(
                _parse_instruction(name, item, arity, raw["mode"], False)
                for item in raw["instructions"]))
        # The instruction wire format gained an optional per-occurrence
        # precedence override.  Completed exports are deliberately read-only,
        # so accept the previous shape and normalize it instead of making a
        # user rebuild every already-published library just to render it.
        common = {"kind", "index", "mode"}
        if (kind in ("argument", "binder", "body") and
                type(raw.get("index")) is int and 0 <= raw["index"] < arity and
                raw.get("mode") == mode):
            if kind == "argument":
                fields = common | {"max_precedence", "precedence"}
                legacy_fields = common | {"max_precedence"}
                if set(raw) in (fields, legacy_fields) and type(raw["max_precedence"]) is bool:
                    precedence = raw.get("precedence")
                    if (set(raw) == legacy_fields or precedence is None or
                            type(precedence) is int and 0 <= precedence <= MAX_PRECEDENCE):
                        return TemplateInstruction(
                            kind, index=raw["index"], mode=raw["mode"],
                            max_precedence=raw["max_precedence"],
                            precedence=None if set(raw) == legacy_fields else precedence)
            elif kind == "binder":
                fields = common | {"depth"}
                legacy_fields = fields | {"max_precedence"}
                if (set(raw) in (fields, legacy_fields) and type(raw["depth"]) is int and
                        raw["depth"] >= 1 and
                        (set(raw) == fields or type(raw["max_precedence"]) is bool)):
                    return TemplateInstruction(kind, index=raw["index"], depth=raw["depth"],
                                               mode=raw["mode"])
            else:
                fields = common | {"depth", "max_precedence", "precedence"}
                legacy_fields = common | {"depth", "max_precedence"}
                if (set(raw) in (fields, legacy_fields) and type(raw["depth"]) is int and
                        raw["depth"] >= 0 and type(raw["max_precedence"]) is bool):
                    precedence = raw.get("precedence")
                    if (set(raw) == legacy_fields or precedence is None or
                            type(precedence) is int and 0 <= precedence <= MAX_PRECEDENCE):
                        return TemplateInstruction(
                            kind, index=raw["index"], depth=raw["depth"], mode=raw["mode"],
                            max_precedence=raw["max_precedence"],
                            precedence=None if set(raw) == legacy_fields else precedence)
    raise ValueError(f"L2T004: invalid frozen template instruction for {name}")


def parse_parameter_templates(name: str, raw_templates, infos: tuple[str, ...]) -> tuple[ParameterTemplate, ...]:
    if raw_templates is None:
        return ()
    if not isinstance(raw_templates, list):
        raise ValueError(f"L2T008: invalid frozen parameter_template for {name}")
    templates = tuple(_parse_parameter_template(name, raw, infos) for raw in raw_templates)
    languages = [template.language for template in templates]
    if len(languages) != len(set(languages)):
        raise ValueError(f"L2T008: duplicate parameter_template language for {name}")
    return templates


def select_parameter_template(templates: tuple[ParameterTemplate, ...],
                              language: str = "zh") -> ParameterTemplate | None:
    by_language = {template.language: template for template in templates}
    for candidate in _languages(language):
        template = by_language.get(candidate)
        if template is not None:
            return template
    return None


def _parse_parameter_template(name: str, raw: dict, infos: tuple[str, ...]) -> ParameterTemplate:
    fields = {"lang", "mode", "content", "auto_arity", "argument_indices", "instructions"}
    if not isinstance(raw, dict) or set(raw) != fields:
        raise ValueError(f"L2T008: incomplete or unknown frozen parameter_template fields for {name}")
    language, mode = raw["lang"], raw["mode"]
    if ((language is not None and (not isinstance(language, str) or not language)) or
            not isinstance(mode, str) or mode not in MODES or
            not isinstance(raw["content"], str) or not raw["content"] or
            type(raw["auto_arity"]) is not bool):
        raise ValueError(f"L2T008: invalid frozen parameter_template for {name}")
    indices = raw["argument_indices"]
    expected = [i for i, info in enumerate(infos) if info == "explicit"] if raw["auto_arity"] else list(range(len(infos)))
    if not _indices(indices) or indices != expected:
        raise ValueError(f"L2T002: invalid frozen parameter_template argument_indices for {name}")
    if not isinstance(raw["instructions"], list) or not raw["instructions"]:
        raise ValueError(f"L2T004: missing frozen parameter_template instructions for {name}")
    instructions = tuple(_parse_parameter_instruction(name, item, len(indices), mode) for item in raw["instructions"])
    return ParameterTemplate(mode, raw["content"], language, raw["auto_arity"], tuple(indices), instructions)


def _parse_parameter_instruction(name: str, raw, arity: int, mode: str,
                                 allow_switch: bool = True) -> TemplateInstruction:
    if isinstance(raw, dict):
        kind = raw.get("kind")
        if kind == "literal" and set(raw) == {"kind", "content"} and isinstance(raw["content"], str):
            return TemplateInstruction(kind, content=raw["content"])
        if (kind == "mode_switch" and allow_switch and set(raw) == {"kind", "mode", "instructions"}
                and raw["mode"] == ("text" if mode == "formula" else "formula")
                and isinstance(raw["instructions"], list) and raw["instructions"]):
            return TemplateInstruction(kind, mode=raw["mode"], instructions=tuple(
                _parse_parameter_instruction(name, item, arity, raw["mode"], False)
                for item in raw["instructions"]))
        if kind in ("self", "type") and set(raw) == {"kind", "mode"} and raw.get("mode") == mode:
            return TemplateInstruction(kind, mode=mode)
        if (kind == "argument" and set(raw) == {"kind", "index", "mode"} and
                type(raw.get("index")) is int and 0 <= raw["index"] < arity and
                raw.get("mode") == mode):
            return TemplateInstruction(kind, index=raw["index"], mode=mode)
    raise ValueError(f"L2T004: invalid frozen parameter_template instruction for {name}")
