#!/usr/bin/env python3
"""Frozen declaration names are adapted from a module's exported records."""

from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools/ps4html"))

from Lean2TeX.configuration import interpret
from Lean2TeX.core import Expr2TeX
from Lean2TeX.names import select_name
from Lean2TeX.names import validate_names


def definition(name, *, default_template=None, kind="concept", default=False):
    return {"names": [] if default else [{"lang": "zh", "value": name}],
            "tags": [], "var_name": "", "kind": kind, "wrapper_index": None,
            "alias_target": None, "templates": [], "default_template": default_template,
            "calc_symbol": None, "parameter_template": [], "extra": {}, "arity": 0,
             "binder_infos": [], "parameter_argument_indices": []}


def app(fn, arg):
    return {"kind": "app", "fn": fn, "arg": arg}


def constant(name):
    return {"kind": "const", "name": name, "levels": []}


def literal(value):
    return {"kind": "lit", "lit": {"kind": "literal.nat", "value": value}}


class FrozenNamesTest(unittest.TestCase):
    def test_module_records_select_names_without_expression_metadata(self):
        config = interpret({("decl", "Names.value"): definition("Earlier value"),
                            ("decl", "Names.result"): definition("Earlier theorem", kind="theorem")})
        self.assertEqual(select_name(config.declaration_names["Names.value"], "zh", "Names.value"), "Earlier value")
        self.assertEqual(select_name(config.theorem_names["Names.result"][0], "zh", "Names.result", theorem=True), "Earlier theorem")
        defaults = interpret({("decl", "Names.value"): definition("Names.value", default_template=None, default=True),
                              ("decl", "Names.result"): definition("Names.result", kind="theorem", default=True)})
        self.assertEqual(select_name(defaults.declaration_names["Names.value"], "en", "Names.value"), "Names.value")
        self.assertEqual(select_name(defaults.theorem_names["Names.result"][0], "en", "Names.result", theorem=True), "result")
        self.assertEqual(defaults.variable_prefixes["Names.value"], "")
        self.assertIn("Names.result", defaults.registry.theorems)
        self.assertNotIn("Names.value", defaults.registry.theorems)

    def test_language_fallbacks_and_tag_multiplicity(self):
        names = [{"lang": "zh", "value": "中文"}, {"lang": "en", "value": "English"}]
        self.assertEqual(select_name(names, "zh", "Names.result", theorem=True), "中文")
        self.assertEqual(select_name(names, "fr", "Names.result", theorem=True), "English")
        self.assertEqual(select_name([{"lang": None, "value": "Neutral"}], "zh", "Names.result"), "Neutral")
        self.assertEqual(select_name([{"lang": "zh", "value": "中文"}], "en", "Names.result", theorem=True), "result")
        self.assertEqual(select_name([], "en", "Names.result"), "Names.result")
        fields = definition("Example")
        fields["tags"] = [{"lang": "zh", "value": "重复"}, {"lang": "zh", "value": "重复"}]
        validate_names(fields, "Names.result")
        fields["names"].append({"lang": "zh", "value": "Duplicate"})
        with self.assertRaisesRegex(ValueError, "duplicate name language"):
            validate_names(fields, "Names.result")

    def test_old_export_requires_rebuild(self):
        fields = definition("Example")
        fields["name"] = "old"
        with self.assertRaisesRegex(ValueError, "rebuild exports"):
            interpret({("decl", "Names.result"): fields})

    def test_wrapper_matches_partially_applied_native_telescope(self):
        fields = definition("OfNat.ofNat")
        fields.update(kind="wrapper", wrapper_index=1, arity=3,
                      binder_infos=["implicit", "explicit", "instance"],
                      parameter_argument_indices=[1])
        config = interpret({("decl", "OfNat.ofNat"): fields})
        renderer = Expr2TeX.from_config(config)
        expression = app(app(constant("OfNat.ofNat"), constant("Nat")), literal(0))
        self.assertEqual(renderer.render(expression, parent="Formula"), "0")

    def test_wrapper_falls_back_before_raw_slot_and_after_native_arity(self):
        fields = definition("OfNat.ofNat")
        fields.update(kind="wrapper", wrapper_index=1, arity=3,
                      binder_infos=["implicit", "explicit", "instance"],
                      parameter_argument_indices=[1])
        renderer = Expr2TeX.from_config(interpret({("decl", "OfNat.ofNat"): fields}))
        head = constant("OfNat.ofNat")
        self.assertEqual(renderer.convert(head).kind, "const")
        self.assertEqual(renderer.convert(app(head, constant("Nat"))).kind, "application")
        overapplied = app(app(app(app(head, constant("Nat")), literal(0)), constant("inst")),
                          constant("extra"))
        self.assertEqual(renderer.convert(overapplied).kind, "application")

    def test_variable_names_escape_literal_underscores(self):
        from Lean2TeX.variable import math_name
        self.assertEqual(math_name("hη₁_bound"), r"hη₁\_bound")
        self.assertEqual(math_name("x₁"), r"x_{1}")

    def test_parameter_template_multilingual_selection_and_rendering(self):
        fields = definition("Vector")
        fields.update(
            arity=2,
            binder_infos=["implicit", "explicit"],
            parameter_argument_indices=[1],
            parameter_template=[
                {
                    "lang": None,
                    "mode": "formula",
                    "content": "self\\in type",
                    "auto_arity": True,
                    "argument_indices": [1],
                    "instructions": [
                        {"kind": "self", "mode": "formula"},
                        {"kind": "literal", "content": "\\in "},
                        {"kind": "type", "mode": "formula"},
                    ],
                },
                {
                    "lang": "zh",
                    "mode": "text",
                    "content": "$self$ 是长度为 $arg(0)$ 的向量",
                    "auto_arity": True,
                    "argument_indices": [1],
                    "instructions": [
                        {"kind": "mode_switch", "mode": "formula",
                         "instructions": [{"kind": "self", "mode": "formula"}]},
                        {"kind": "literal", "content": " 是长度为 "},
                        {"kind": "mode_switch", "mode": "formula",
                         "instructions": [{"kind": "argument", "index": 0, "mode": "formula"}]},
                        {"kind": "literal", "content": " 的向量"},
                    ],
                },
                {
                    "lang": "en",
                    "mode": "text",
                    "content": "vector $self$ of type $arg(0)$ and length $arg(1)$",
                    "auto_arity": False,
                    "argument_indices": [0, 1],
                    "instructions": [
                        {"kind": "literal", "content": "vector "},
                        {"kind": "mode_switch", "mode": "formula",
                         "instructions": [{"kind": "self", "mode": "formula"}]},
                        {"kind": "literal", "content": " of type "},
                        {"kind": "mode_switch", "mode": "formula",
                         "instructions": [{"kind": "argument", "index": 0, "mode": "formula"}]},
                        {"kind": "literal", "content": " and length "},
                        {"kind": "mode_switch", "mode": "formula",
                         "instructions": [{"kind": "argument", "index": 1, "mode": "formula"}]},
                    ],
                },
            ],
        )
        config = interpret({("decl", "Vector"): fields})
        renderer = Expr2TeX.from_config(config)
        variable = {"kind": "mdata", "data": {"ProofScript.userName": "v"},
                    "expr": {"kind": "fvar", "id": "v1"}}
        type_expr = app(app(constant("Vector"), constant("Nat")), literal(3))
        zh_text = renderer.render_parameter(variable, type_expr, language="zh")
        self.assertIn(" 是长度为 $3$ 的向量", zh_text)
        en_text = renderer.render_parameter(variable, type_expr, language="en")
        self.assertIn(" of type $\\operatorname{Nat}$ and length $3$", en_text)
        fr_text = renderer.render_parameter(variable, type_expr, language="fr")
        self.assertTrue(fr_text.startswith("$") and "\\in " in fr_text and fr_text.endswith("$"))

        duplicate = dict(fields)
        duplicate["parameter_template"] = [fields["parameter_template"][1], fields["parameter_template"][1]]
        with self.assertRaisesRegex(ValueError, "duplicate parameter_template language"):
            interpret({("decl", "Vector"): duplicate})


if __name__ == "__main__":
    unittest.main()
