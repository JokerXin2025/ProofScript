"""Convert native expressions and occurrence metadata into semantic display trees."""

from __future__ import annotations

from dataclasses import dataclass
import json

from .expr import flatten_app, unwrap_mdata
from .macros import MacroRegistry
from .model import DisplayNode, RenderDiagnostic, RenderLimitError
from .variable import VariableAllocator, is_anonymous_name, math_name
from .numerals import decimal_digits


@dataclass(frozen=True)
class _Binding:
    name: str
    bind_id: str
    generated: bool
    lean_name: str | None
    binder_info: object
    binder_kind: str
    binder_occurrence_id: str
    variable_type: str | None
    variable_value: str | None


class SemanticConverter:
    MAX_EXPANDED_NODES = 16_384
    MAX_DEPTH = 256

    def __init__(self, registry: MacroRegistry, allocator: VariableAllocator):
        self.registry = registry
        self.allocator = allocator
        self.diagnostics: list[RenderDiagnostic] = []
        self._binding_counter = 0
        self._tree_counter = 0
        self._occurrence_counter = 0

    def convert(self, expr: dict) -> DisplayNode:
        self.diagnostics.clear()
        self._binding_counter = 0
        self._expanded_nodes = 0
        self._depth = 0
        self._tree_counter += 1
        self._tree_scope = f"e{self._tree_counter}"
        with self.allocator.transaction():
            root = self._convert(expr, (), [])
            if root.kind == "wrapper":
                # The complete expression is below even a root-level unwrap.
                # Keep the wrapper as an independent occurrence below the root.
                root = DisplayNode("expression", "expression", [root], metadata={
                    "originalExprKind": "app",
                })
            self._link_occurrences(root)
            return root

    def convert_relation_head(self, expr: dict) -> DisplayNode | None:
        """A calc symbol denotes its constant head, without displaying arguments."""
        self.diagnostics.clear()
        self._expanded_nodes = 0
        head, args = flatten_app(expr, visit=self._visit)
        structural, _ = unwrap_mdata(head, visit=self._visit)
        if not isinstance(structural, dict) or structural.get("kind") != "const":
            return None
        node = self.convert(head)
        macro = self.registry.get(structural["name"])
        node.kind = macro.kind if macro is not None else "const"
        whole, data = unwrap_mdata(expr)
        node.metadata.update(_occurrence_details(data))
        node.metadata.update(headConst=structural["name"], rawArgumentCount=len(args),
                             originalExprKind=whole.get("kind"))
        return node

    def _convert(self, expr: object, path: tuple[int, ...], bindings: list[_Binding]) -> DisplayNode:
        self._visit()
        if self._depth >= self.MAX_DEPTH:
            raise RenderLimitError(f"Expression conversion exceeds depth limit {self.MAX_DEPTH}")
        self._depth += 1
        try:
            structural, data = unwrap_mdata(expr, visit=self._visit)
            node = self._convert_node(structural, path, bindings, expr)
            if isinstance(structural, dict):
                node.metadata.setdefault("originalExprKind", structural.get("kind"))
                node.metadata.update(_occurrence_details(data))
            return node
        finally:
            self._depth -= 1

    def _visit(self) -> None:
        # A small shared DAG may denote an exponentially larger display tree.
        # Bound expanded work rather than just the number of wire-table nodes.
        self._expanded_nodes += 1
        if self._expanded_nodes > self.MAX_EXPANDED_NODES:
            raise RenderLimitError(
                f"Expression conversion exceeds {self.MAX_EXPANDED_NODES} expanded nodes; "
                "the expression requires excessive display expansion")

    def _convert_node(self, expr: object, path: tuple[int, ...], bindings: list[_Binding], occurrence: object) -> DisplayNode:
        if not isinstance(expr, dict):
            self._diagnose("L2T010", "expression occurrence is not an object", path)
            return DisplayNode("invalid", "unknown", metadata={"originalExprKind": type(expr).__name__})
        kind = expr.get("kind")
        if kind == "app":
            return self._convert_app(occurrence, path, bindings)
        if kind == "const":
            name = str(expr.get("name", ""))
            _, data = unwrap_mdata(occurrence)
            declaration = _declaration_details(data)
            is_theorem = name in self.registry.theorems
            chain = [name] if is_theorem else self.registry.alias_chain(name)
            metadata = {
                "leanName": name, "displayName": chain[-1], "aliasChain": chain,
                "traits": ("alias",) if len(chain) > 1 else (), "originalExprKind": kind,
                "declaration": declaration, "levels": expr.get("levels"),
            }
            if len(chain) > 1:
                metadata["aliasTarget"] = {"name": chain[-1]}
            if is_theorem or chain[-1] in self.registry.theorems:
                return DisplayNode(name, "theorem", metadata=metadata)
            macro = self.registry.get(name)
            if macro is not None and macro.templates and macro.arity == 0:
                return DisplayNode(macro.name, macro.kind, metadata={
                    **metadata, "headConst": name, "rawArgumentCount": 0,
                })
            return DisplayNode(name, "const", metadata=metadata)
        if kind == "lit":
            literal = expr.get("lit", {})
            value = literal.get("value", "?") if isinstance(literal, dict) else "?"
            literal_kind = literal.get("kind") if isinstance(literal, dict) else None
            text = decimal_digits(value) if literal_kind == "literal.nat" else str(value)
            return DisplayNode(text, "literal", metadata={"value": text, "literalKind": literal_kind, "originalExprKind": kind})
        if kind == "fvar":
            return self._convert_fvar(expr, occurrence)
        if kind == "bvar":
            index = expr.get("index", -1)
            if isinstance(index, int) and 0 <= index < len(bindings):
                binding = bindings[index]
                return DisplayNode(binding.name, "bvar", generated=binding.generated,
                                   metadata={"bindRef": binding.bind_id, "index": index,
                                             "leanName": binding.lean_name, "binderInfo": binding.binder_info,
                                             "binderKind": binding.binder_kind,
                                             "binderOccurrenceId": binding.binder_occurrence_id,
                                             "variableType": binding.variable_type,
                                             "variableValue": binding.variable_value})
            self._diagnose("L2T003", f"unbound bvar index {index}", path)
            return DisplayNode(f"bvar {index}", "unknown", metadata={"originalExprKind": kind})
        if kind in ("forallE", "lam"):
            return self._convert_binder(expr, path, bindings, occurrence)
        if kind == "letE":
            return self._convert_let(expr, path, bindings, occurrence)
        if kind == "proj":
            child = self._convert(expr.get("expr"), path + (0,), bindings)
            field = f"{expr.get('typeName', '?')}.{expr.get('index', '?')}"
            return DisplayNode(field, "projection", [child], metadata={"typeName": expr.get("typeName"), "index": expr.get("index")})
        if kind == "sort":
            level = expr.get("level", {})
            name = "Prop" if isinstance(level, dict) and level.get("kind") == "level.zero" else "Type"
            return DisplayNode(name, "sort", metadata={"level": level})
        if kind == "mvar":
            return DisplayNode("?", "metavariable", metadata={"id": expr["id"]})
        self._diagnose("L2T010", f"unknown expression kind {kind!r}", path)
        return DisplayNode(str(kind or "missing"), "unknown", metadata={"originalExprKind": kind})

    def _convert_app(self, expr: dict, path, bindings) -> DisplayNode:
        try:
            head, args = flatten_app(expr, visit=self._visit)
        except (AttributeError, KeyError):
            self._diagnose("L2T010", "malformed application", path)
            return DisplayNode("malformed app", "unknown")
        structural_head, _ = unwrap_mdata(head)
        head_name = structural_head.get("name") if isinstance(structural_head, dict) and structural_head.get("kind") == "const" else None
        if isinstance(head_name, str):
            name = head_name
            chain = self.registry.alias_chain(name)
            canonical_name = chain[-1]
            _, head_data = unwrap_mdata(head)
            if name in self.registry.theorems or canonical_name in self.registry.theorems:
                return self._application_fallback(head, args, path, bindings, name)
            levels = structural_head.get("levels")
            identity = {"leanName": name, "displayName": canonical_name, "aliasChain": chain,
                        "traits": ("alias",) if len(chain) > 1 else (),
                        "declaration": _declaration_details(head_data),
                        "levels": levels,
                        "headExpressionType": _string(head_data, "ProofScript.exprType")}
            if len(chain) > 1:
                identity["aliasTarget"] = {"name": canonical_name}
            unwrap = self.registry.unwraps.get(name) or self.registry.unwraps.get(canonical_name)
            if unwrap is not None:
                # Lean's expression graph omits synthesized implicit arguments
                # (most notably the instance argument of OfNat.ofNat).  A
                # wrapper therefore cannot require the native telescope to be
                # fully applied: it is enough that the configured raw slot is
                # present, while overapplication is still a fallback.
                if unwrap.argument < len(args) <= unwrap.arity:
                    child = self._convert(args[unwrap.argument], path + (unwrap.argument,), bindings)
                    return DisplayNode(name, "wrapper", [child], metadata={
                        **identity, "traits": (*identity["traits"], "wrapper"),
                        "headConst": name, "rawArgumentCount": len(args),
                        "unwrapArgument": unwrap.argument, "unwrapRuleName": unwrap.name,
                        "originalExprKind": "app",
                    })
                return self._application_fallback(head, args, path, bindings, name)
            macro = self.registry.get(canonical_name)
            if macro is not None:
                if not macro.templates or len(args) != macro.arity:
                    return self._application_fallback(head, args, path, bindings, name)
                # Each native slot is converted exactly once. All templates,
                # including raw/explicit variants and structural fallbacks,
                # share these children and their allocated variable identities.
                children = [self._convert(arg, path + (index,), bindings) for index, arg in enumerate(args)]
                display = DisplayNode(canonical_name, macro.kind, children, metadata={
                    **identity, "headConst": name, "rawArgumentCount": len(args),
                    "originalExprKind": "app",
                })
                return display
        if head_name is not None:
            self._diagnose("L2T009", "using application fallback", path, head_name)
        return self._application_fallback(head, args, path, bindings, head_name)

    def _application_fallback(self, head, args, path, bindings, name):
        converted_head = self._convert(head, path + (0,), bindings)
        if converted_head.metadata.get("originalExprKind") == "const" and converted_head.kind != "theorem":
            # Even an overapplied zero-arity declaration uses its ordinary name
            # as the application head, rather than its zero-argument template.
            converted_head.kind = "const"
        children = [converted_head] + [self._convert(arg, path + (i + 1,), bindings) for i, arg in enumerate(args)]
        metadata = {"headConst": name, "rawArgumentCount": len(args)}
        if isinstance(name, str):
            chain = self.registry.alias_chain(name)
            structural_head, head_data = unwrap_mdata(head)
            metadata.update(leanName=name, displayName=chain[-1], aliasChain=chain,
                            traits=("alias",) if len(chain) > 1 else (),
                            declaration=_declaration_details(head_data),
                            levels=structural_head.get("levels"),
                            headExpressionType=_string(head_data, "ProofScript.exprType"))
            if len(chain) > 1:
                metadata["aliasTarget"] = {"name": chain[-1]}
        return DisplayNode("application", "application", children, metadata=metadata)

    def _convert_fvar(self, expr, occurrence) -> DisplayNode:
        fvar_id = expr["id"]
        _, data = unwrap_mdata(occurrence)
        raw_name = data.get("ProofScript.userName")
        generated = is_anonymous_name(raw_name)
        name = self.allocator.allocate(data.get("ProofScript.type"), fvar_id=fvar_id) if generated else math_name(raw_name)
        return DisplayNode(name, "fvar", generated=generated, metadata={
            "leanName": raw_name, "fvarId": fvar_id,
            "variableKind": _string(data, "ProofScript.variableKind"),
            "variableType": _string(data, "ProofScript.variableType"),
            "variableValue": _string(data, "ProofScript.variableValue"),
        })

    def _new_binding(self, expr, occurrence) -> tuple[_Binding, DisplayNode]:
        raw_name = expr.get("declName" if expr.get("kind") == "letE" else "binderName", "")
        _, data = unwrap_mdata(occurrence)
        generated = is_anonymous_name(raw_name)
        name = self.allocator.allocate(data.get("ProofScript.type")) if generated else math_name(raw_name)
        bind_id = f"{self._tree_scope}:b{self._binding_counter}"
        self._binding_counter += 1
        binder_id = self._next_occurrence_id()
        binder_kind = expr.get("kind")
        variable_type = _string(data, "ProofScript.variableType")
        variable_value = _string(data, "ProofScript.variableValue")
        binding = _Binding(name, bind_id, generated, raw_name, expr.get("binderInfo"),
                           binder_kind, binder_id, variable_type, variable_value)
        binder = DisplayNode(name, "binder", generated=generated, metadata={
            "bindId": bind_id, "leanName": raw_name,
            "binderInfo": expr.get("binderInfo"),
            "binderKind": binder_kind,
            "variableType": variable_type,
            "variableValue": variable_value,
        }, occurrence_id=binder_id)
        return binding, binder

    def _convert_binder(self, expr, path, bindings, occurrence) -> DisplayNode:
        binding, binder = self._new_binding(expr, occurrence)
        type_display = self._convert(expr.get("binderType"), path + (0,), bindings)
        body = self._convert(expr.get("body"), path + (1,), [binding] + bindings)
        kind = "forall" if expr.get("kind") == "forallE" else "lambda"
        return DisplayNode(kind, kind, [binder, type_display, body], metadata={
            "isArrow": kind == "forall" and not _uses_outer_bvar(expr.get("body"), visit=self._visit),
            "binderInfo": expr.get("binderInfo"),
        })

    def _convert_let(self, expr, path, bindings, occurrence) -> DisplayNode:
        binding, binder = self._new_binding(expr, occurrence)
        value = self._convert(expr.get("value"), path + (0,), bindings)
        body = self._convert(expr.get("body"), path + (1,), [binding] + bindings)
        return DisplayNode("let", "let", [binder, value, body])

    def _next_occurrence_id(self) -> str:
        identity = f"{self._tree_scope}:o{self._occurrence_counter}"
        self._occurrence_counter += 1
        return identity

    def _link_occurrences(self, root: DisplayNode) -> None:
        # The ID is local to one converter's render session; a page renderer
        # prefixes it with the theorem and language-panel instance.
        pending = [(root, None)]
        while pending:
            node, parent_id = pending.pop()
            if node.occurrence_id is None:
                node.occurrence_id = self._next_occurrence_id()
            node.parent_id = parent_id
            pending.extend((child, node.occurrence_id) for child in reversed(node.children))

    def _diagnose(self, code, message, path, constant=None) -> None:
        self.diagnostics.append(RenderDiagnostic("warning", code, message, constant, path))


def _uses_outer_bvar(expr: object, depth: int = 0, *, visit=None) -> bool:
    """Whether expr references the binder immediately outside it."""
    # A macro can omit a deeply nested source argument from its display tree.
    # Inspecting that source still consumes work, without Python recursion.
    pending = [(expr, depth)]
    while pending:
        current, depth = pending.pop()
        if visit is not None:
            visit()
        current, _ = unwrap_mdata(current, visit=visit)
        if not isinstance(current, dict):
            continue
        kind = current.get("kind")
        if kind == "bvar":
            if current.get("index") == depth:
                return True
            continue
        extra = 1 if kind in ("forallE", "lam", "letE") else 0
        for key in ("expr", "value", "body", "binderType", "type", "arg", "fn"):
            value = current.get(key)
            if isinstance(value, dict):
                pending.append((value, depth + extra if key == "body" else depth))
    return False


def _string(data: dict, key: str) -> str | None:
    value = data.get(key)
    return value if isinstance(value, str) else None


def _occurrence_details(data: dict) -> dict:
    return {"expressionType": _string(data, "ProofScript.exprType"),
            "expressionText": _string(data, "ProofScript.exprText")}


def _declaration_details(data: dict) -> dict:
    levels = _string(data, "ProofScript.levelParams")
    try:
        parsed = json.loads(levels) if levels is not None else None
        if not isinstance(parsed, list) or any(not isinstance(item, str) for item in parsed):
            parsed = None
    except (ValueError, TypeError):
        parsed = None
    unsafe = data.get("ProofScript.declarationUnsafe")
    partial = data.get("ProofScript.declarationPartial")
    return {"kind": _string(data, "ProofScript.declarationKind"),
            "type": _string(data, "ProofScript.declarationType"),
            "levelParams": parsed,
            "unsafe": unsafe if type(unsafe) is bool else None,
            "partial": partial if type(partial) is bool else None}
