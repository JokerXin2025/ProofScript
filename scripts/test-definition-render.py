#!/usr/bin/env python3
"""Regression tests for definition-component formula boundaries."""

import sys
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools/ps4html"))

from PS4HTML.Rules.definition import _math


class DefinitionRenderTests(unittest.TestCase):
    def test_bare_formula_gets_math_delimiters(self):
        self.assertEqual(_math(r"\operatorname{Nat}"), r"$\operatorname{Nat}$")

    def test_render_root_keeps_delimiters_inside_root(self):
        value = (r"[[PS4HTML-ROOT-r1]]\operatorname{Nat}"
                 r"[[PS4HTML-ENDROOT-r1]]")
        self.assertEqual(
            _math(value),
            r"[[PS4HTML-ROOT-r1]]$\operatorname{Nat}$[[PS4HTML-ENDROOT-r1]]",
        )
        self.assertNotIn(r"$[[PS4HTML-ROOT", _math(value))
        self.assertNotIn(r"ROOT-r1]]$\operatorname{Nat}[[", _math(value))


if __name__ == "__main__":
    unittest.main()
