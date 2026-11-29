import assert from "node:assert/strict";
import fs from "node:fs";
import vm from "node:vm";

const source = fs.readFileSync(new URL("../tools/ps4html/PS4HTML/assets/js/declaration-search.js", import.meta.url), "utf8");
const window = {};
const document = {
    querySelector: () => null,
    getElementById: () => null,
};
vm.runInNewContext(source, {window, document});
assert.match(source, /ps4html:languagechange/);
assert.match(source, /render\(true\)/);
assert.match(source, /aria-controls/);
assert.match(source, /trigger\.focus\(\)/);
assert.match(source, /resultName\(entry\)/);
assert.match(source, /item\.addEventListener\("click"/);
assert.match(source, /event\.clientX < rect\.left/);
assert.match(source, /setStatus\("all"\)/);
const protocol = window.PS4HTMLDeclarationSearch;
assert.equal(protocol.normalize("  Ａ  \nＢ "), "a b");

const records = [
    {identity: {kind: "script", target: ["Demo", "rule"]}, value: {names: [{lang: "zh", value: "规则"}]}},
    {identity: {kind: "decl", target: ["Demo", "add"]}, value: {
        names: [{lang: "zh", value: "加法"}, {lang: "en", value: "addition"}],
        tags: [{lang: "zh", value: "运算"}, {lang: "zh", value: "二元"}, {lang: "en", value: "operator"}],
    }},
    {identity: {kind: "decl", target: ["Demo", "mul"]}, value: {
        names: [{lang: "en", value: "multiplication"}],
        tags: [{lang: "en", value: "operator"}],
    }},
];
const declarations = protocol.declarations(records);
assert.equal(declarations.length, 2);
assert.deepEqual(declarations.map(item => item.leanName), ["Demo.add", "Demo.mul"]);
assert.equal(protocol.match(declarations[0], "加法", "zh"), 100);
assert.equal(protocol.match(declarations[0], "运", "zh"), 70);
assert.equal(protocol.match(declarations[0], "法", "zh"), 60);
assert.equal(protocol.match(declarations[0], "addition", "zh"), 0);
assert.equal(protocol.match(declarations[1], "运算", "zh"), 0);
assert.deepEqual(protocol.entries(declarations[0].record, "tags", "zh"), ["运算", "二元"]);
assert.equal(protocol.resultName({names: [], leanName: "Demo.unnamed"}), null);
assert.equal(protocol.resultName({names: ["显示名"], leanName: "Demo.named"}), "显示名");
assert.deepEqual(JSON.parse(JSON.stringify(protocol.tooltipData(declarations[0]))), {
    category: "concept",
    entity: {leanName: "Demo.add", declaration: null},
    occurrence: {
        expressionText: "Demo.add",
        expressionType: null,
        leanName: "Demo.add",
        rawArgumentCount: null,
    },
});
const withFacts = {
    ...declarations[0],
    record: {...declarations[0].record, facts: {declarationKind: "definition", declarationType: "Nat → Nat → Nat"},
        value: {...declarations[0].record.value, arity: 2}},
};
assert.deepEqual(JSON.parse(JSON.stringify(protocol.tooltipData(withFacts))), {
    category: "concept",
    entity: {leanName: "Demo.add", declaration: {kind: "definition", type: "Nat → Nat → Nat"}},
    occurrence: {
        expressionText: "Demo.add",
        expressionType: "Nat → Nat → Nat",
        leanName: "Demo.add",
        rawArgumentCount: 2,
    },
});
console.log("Declaration search protocol checks passed.");
