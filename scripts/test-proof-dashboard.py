"""Static ordinary-step dashboards honor recorded root ownership and missing data."""

from pathlib import Path
import re
import sys
import unittest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools/ps4html"))

DASHBOARD_CSS = (ROOT / "tools/ps4html/PS4HTML/assets/css/proof-dashboard.css").read_text()
STATEMENT_CSS = (ROOT / "tools/ps4html/PS4HTML/assets/css/theorem-statement.css").read_text()

from PS4HTML.engine import ProofEngine
from PS4HTML.render_rules import validate_record
from PS4HTML.schema import validate_document


def expr(ref):
    return {"$ref": ref}


def plain(value):
    return {"kind": "plain", "value": value}


def expression(ref):
    return {"kind": "expression", "value": expr(ref)}


def column(values):
    return {"kind": "array", "value": values}


def context(values, stage):
    return {f"$context_{stage}": {
        "parameters": [{"variable": expr(f"e{1000 + sum(ord(char) for char in name)}"),
                         "type": expression(ref["$ref"])["value"], "instance": False}
                       for name, ref in values.items()],
        "conditions": []}}


def fixture(step, board=(), kind="tactic", language="zh"):
    roots = []
    for key, value in step.items():
        if key in ("$context_before", "$context_after") and isinstance(value, dict):
            for index, parameter in enumerate(value["parameters"]):
                roots.extend([["proof", 0, key, "parameters", index, field]
                              for field in ("variable", "type")])
        elif isinstance(value, dict) and value.get("kind") == "expression":
            roots.append(["proof", 0, key, "value"])
    expressions = {"e0": {"kind": "fvar", "id": "h"}}
    expressions.update({f"e{i}": {"kind": "lit", "lit": {"kind": "literal.nat", "value": i}}
                        for i in range(1, 5)})
    for key, value in step.items():
        if key in ("$context_before", "$context_after"):
            for parameter in value["parameters"]:
                reference = parameter["variable"]["$ref"]
                expressions.setdefault(reference, {"kind": "fvar", "id": reference})
    doc = {"recordingProtocol": 2, "module": "Test.Dashboard", "code": "",
           "statement": {"parameters": [], "conditions": [], "conclusion": expr("e0")},
           "expressions": expressions,
           "expressionRoots": sorted(roots + [["statement", "conclusion"]],
                                     key=lambda path: tuple((0, x) if isinstance(x, str) else (1, x) for x in path)),
           "proof": [step]}
    # Only reachable expression nodes may appear in a proof graph.
    from PS4HTML.schema import json_path
    ordered = []
    for root in doc["expressionRoots"]:
        ref = json_path(doc, root)["$ref"]
        if ref not in ordered:
            ordered.append(ref)
    remap = {ref: f"e{index}" for index, ref in enumerate(ordered)}
    doc["expressions"] = {remap[key]: value for key, value in doc["expressions"].items() if key in remap}
    for root in doc["expressionRoots"]:
        json_path(doc, root)["$ref"] = remap[json_path(doc, root)["$ref"]]
    resolver = validate_document(doc)
    rule = {"ruleId": "Test.dashboard", "kind": kind,
             "fields": {"renderer": "default", "template": [{"lang": "zh", "tag": "证明", "content": ""}],
                       "board": list(board)}}
    engine = ProofEngine([], rules={"Test.dashboard": rule}, expression_resolver=resolver, language=language)
    return doc, resolver, rule, engine


class DashboardTests(unittest.TestCase):
    def test_context_rows_keep_markers_and_content_on_one_flex_line(self):
        self.assertIn(".proof-dashboard-context-row,\n.proof-dashboard-goal {\n    display: flex;", DASHBOARD_CSS)
        self.assertIn(".proof-dashboard-context-row > .proof-dashboard-marker {\n    flex: 0 0 1.5em;", DASHBOARD_CSS)
        self.assertIn(".proof-dashboard-context-row > .statement-parameter-item,\n.proof-dashboard-context-row > .statement-condition-item {\n    display: block;\n    flex: 1 1 auto;", DASHBOARD_CSS)
        self.assertIn(".proof-dashboard-context-row.proof-dashboard-parameters {\n    align-self: start;\n    flex-wrap: wrap;\n    align-items: flex-start;\n    gap: 8px;", DASHBOARD_CSS)
        self.assertIn(".proof-dashboard-context-row.proof-dashboard-parameters > .statement-parameter-item {\n    position: relative;\n    display: inline-flex;", DASHBOARD_CSS)
        self.assertIn("display: inline-flex;\n    flex: 0 0 auto;\n    align-items: center;", DASHBOARD_CSS)
        self.assertIn(".proof-dashboard-context-row.proof-dashboard-parameters .proof-dashboard-marker {\n    position: absolute;\n    top: 2px;", DASHBOARD_CSS)

    def test_statement_layout_keeps_conditions_aligned_with_goal(self):
        self.assertIn("padding: 16px 18px 12px;\n    border: 1px solid transparent;", STATEMENT_CSS)
        self.assertIn("border: 1px solid #d1d5db;", STATEMENT_CSS)
        parameter_rule = STATEMENT_CSS.split(".statement-parameters > span", 1)[1].split(".statement-conclusion:hover", 1)[0]
        self.assertNotIn("transform: translateY(-1px);", parameter_rule)
        self.assertIn("margin: 0;", STATEMENT_CSS)
        self.assertIn('content: "Parameters";', STATEMENT_CSS)
        self.assertIn('.theorem-statement[data-language="zh"] .statement-parameters::before { content: "参数"; }', STATEMENT_CSS)
        self.assertIn(".statement-parameters:hover,\n.statement-parameters:focus-within {\n    border-color: var(--statement-line);", STATEMENT_CSS)
        self.assertIn(".statement-conditions {\n    position: relative;\n    display: grid;\n    grid-template-columns: minmax(0, 1fr);\n    gap: 0;", STATEMENT_CSS)
        self.assertIn("padding: 6px 16px 6px calc(var(--statement-marker-width) + var(--statement-marker-gap));", STATEMENT_CSS)
        self.assertNotIn(".statement-conditions li:hover,", STATEMENT_CSS)
        self.assertIn("border-left: 0;", STATEMENT_CSS)

    def test_context_diff_completed_goal_and_board_order(self):
        board = [{"name": "字段", "value": "foo.bar"}, {"name": "字段", "value": "missing"}]
        step = {"$ruleId": "Test.dashboard", **context({"h": expr("e1"), "gone": expr("e2")}, "before"),
                 **context({"h": expr("e1"), "new": expr("e3")}, "after"),
                "$goal_before": expression("e4"), "$goal_after": plain("completed"), "foo.bar": expression("e1")}
        _, _, _, engine = fixture(step, board)
        page = engine.render([step])
        self.assertIn("原状态", page)
        self.assertIn("新状态", page)
        self.assertIn('class="proof-step  has-dashboard"', page)
        self.assertIn('aria-expanded="false"', page)
        self.assertIn('class="proof-dashboard-reveal"', page)
        self.assertIn('aria-hidden="true" inert', page)
        self.assertIn('<span class="proof-dashboard-goal-mark proof-dashboard-complete"><i class="codicon codicon-check" aria-hidden="true"></i></span>目标已完成', page)
        self.assertIn('<span class="proof-dashboard-goal-mark">⊢</span>', page)
        self.assertIn('class="proof-dashboard-goal-mark proof-dashboard-complete"', page)
        self.assertIn('class="proof-dashboard-marker removed" aria-label="删除">－</span>', page)
        self.assertIn('class="proof-dashboard-marker added" aria-label="新增">＋</span>', page)
        self.assertIn('class="proof-dashboard-context-row proof-dashboard-parameters" role="cell"', page)
        self.assertIn('statement-parameter-item', page)
        self.assertIn('statement-parameter-item proof-dashboard-parameter-changed', page)
        self.assertNotIn('proof-dashboard-name', page)
        self.assertNotIn('class="proof-dashboard-goal changed"', page)
        self.assertEqual(page.count('<div class="proof-dashboard-field">'), 2)
        self.assertIn("未记录", page)

    def test_missing_context_and_goals_and_empty_board(self):
        step = {"$ruleId": "Test.dashboard"}
        _, _, _, engine = fixture(step)
        page = engine.render([step])
        self.assertEqual(page.count('class="codicon codicon-check"'), 0)
        self.assertNotIn('class="proof-dashboard-context-row"', page)
        self.assertNotIn('class="proof-dashboard-board"', page)

    def test_literal_dotted_board_field_and_opaque_plain_json(self):
        board = [{"name": "JSON", "value": "foo.bar"},
                 {"name": "数组", "value": "items"}]
        step = {"$ruleId": "Test.dashboard",
                "foo.bar": plain({"$ref": "<e0>", "rows": [True, None]}),
                "items": column([plain("<x>"), plain("&")])}
        _, _, rule, engine = fixture(step, board)
        rule["fields"]["template"][0]["content"] = "${foo.bar}"
        page = engine.render([step])
        self.assertIn('{&quot;$ref&quot;:&quot;&lt;e0&gt;&quot;,&quot;rows&quot;:[true,null]}', page)
        self.assertIn('&lt;x&gt;, &amp;', page)
        self.assertNotIn('"$ref":"e0"', page)
        rule["fields"]["template"][0]["content"] = "${foo}"
        with self.assertRaisesRegex(ValueError, "Missing recorded template field 'foo'"):
            engine.render([step])

    def test_state_headings_are_translated_with_proof_language(self):
        step = {"$ruleId": "Test.dashboard"}
        _, _, _, engine = fixture(step, language="en")
        page = engine.render([step])
        self.assertIn('<h3 role="columnheader">Original state</h3>', page)
        self.assertIn('<h3 role="columnheader">New state</h3>', page)
        self.assertNotIn('>原状态</h3>', page)

    def test_one_sided_context_is_not_marked_added(self):
        step = {"$ruleId": "Test.dashboard", **context({"h": expr("e1")}, "after")}
        _, _, _, engine = fixture(step)
        page = engine.render([step])
        self.assertIn('class="proof-dashboard-context-row proof-dashboard-parameters" role="cell"', page)
        self.assertNotIn('class="proof-dashboard-marker added"', page)
        self.assertNotIn('class="proof-dashboard-marker removed"', page)
        self.assertIn('proof-dashboard-context-row proof-dashboard-blank', page)

    def test_contexts_render_as_theorem_shaped_snapshots(self):
        step = {"$ruleId": "Test.dashboard", **context({"first": expr("e1"), "shared": expr("e2")}, "before"),
                **context({"shared": expr("e3"), "last": expr("e4")}, "after"),
                "$goal_before": expression("e2"), "$goal_after": expression("e3")}
        _, _, _, engine = fixture(step)
        page = engine.render([step])
        self.assertEqual(page.count('statement-parameter-item'), 4)
        self.assertEqual(page.count('class="proof-dashboard-pair" role="row"'), 1)
        self.assertNotIn('proof-dashboard-name', page)
        self.assertIn('class="proof-dashboard-pair proof-dashboard-goals"', page)

    def test_invalid_context_and_unregistered_roots(self):
        step = {"$ruleId": "Test.dashboard", **context({"h": expr("e1")}, "before")}
        doc, resolver, rule, _ = fixture(step)
        with self.assertRaisesRegex(Exception, "expressionRoots|structural postorder"):
            validate_document({**doc, "expressionRoots": [["statement", "conclusion"]]})
        with self.assertRaisesRegex(ValueError, "Invalid dashboard context"):
            validate_record(rule, {"$ruleId": "Test.dashboard", "$context_before": {"parameters": [], "conditions": [{}]}})

    def test_metadata_does_not_acquire_dashboard(self):
        step = {"$ruleId": "Test.dashboard"}
        _, _, _, engine = fixture(step, kind="metadata")
        self.assertNotIn('class="proof-dashboard"', engine.render([step]))
        self.assertNotIn('aria-expanded="false"', engine.render([step]))


if __name__ == "__main__":
    unittest.main()
