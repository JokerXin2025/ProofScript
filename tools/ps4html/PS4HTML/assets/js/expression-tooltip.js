(function () {
    "use strict";

    // Keep reader-facing classification and the ordered field lists together.
    // Paths only point into the already published interaction record.
    const common = ["expression", "type"];
    const definitions = {
        freeVariable: ["display", "variableType", "variableKind", "variableValue"],
        boundVariable: ["display", "variableType", "index", "binderInfo"],
        binder: ["display", "variableType", "binderInfo", "binderKind", "variableValue"],
        unknownVariable: ["type"],
        universe: ["display", "level"],
        localDefinition: common,
        constant: ["expression", "type", "leanName", "declarationKind", "declarationType", "argumentCount"],
        theorem: ["expression", "type", "leanName", "declarationKind", "declarationType"],
        lambda: ["expression", "type", "binderInfo"],
        implication: common,
        forall: ["expression", "type", "binderInfo"],
        exists: ["expression", "type", "leanName"],
        number: ["literal", "type"],
        string: ["literal", "type"],
        projection: ["expression", "type", "ownerType", "fieldIndex"],
        application: ["expression", "type", "leanName"],
        operator: ["expression", "type", "leanName"],
        relation: ["expression", "type", "leanName"],
        wrapper: ["expression", "type", "leanName"],
        expression: common,
    };

    function classify(data) {
        const kind = data.category;
        const detail = data.occurrence || {};
        if (kind !== "application" && kind !== "wrapper" && kind !== "expression" &&
                detail.headConst === "Exists" &&
                detail.originalExprKind === "app") return "exists";
        if (kind === "forall") return detail.isArrow ? "implication" : "forall";
        if (kind === "literal") return detail.literalKind === "literal.nat" ? "number"
            : detail.literalKind === "literal.str" ? "string" : "expression";
        return ({ fvar: "freeVariable", bvar: "boundVariable", binder: "binder",
            metavariable: "unknownVariable", sort: "universe", let: "localDefinition",
            lambda: "lambda", projection: "projection", wrapper: "wrapper",
            const: "constant", theorem: "theorem", concept: "constant", application: "application",
            operator: "operator",
            relation: "relation" })[kind] || (detail.headConst && kind !== "unknown" ? "constant" : "expression");
    }

    function universe(level, depth = 0) {
        if (!level || depth > 256) return null;
        switch (level.kind) {
            case "level.zero": return "0";
            case "level.param": return level.name;
            case "level.mvar": return "?";
            case "level.succ": {
                let inner = level;
                let count = 0;
                while (inner?.kind === "level.succ" && count + depth < 256) {
                    count++;
                    inner = inner.level;
                }
                const base = universe(inner, depth + count);
                return base === "0" ? String(count) : base ? `${base} + ${count}` : null;
            }
            case "level.max":
            case "level.imax": {
                const left = universe(level.u, depth + 1);
                const right = universe(level.v, depth + 1);
                return left && right ? `${level.kind.slice(6)}(${left}, ${right})` : null;
            }
            default: return null;
        }
    }

    const fields = {
        display: { label: "display", get: d => d.occurrence.display },
        expression: { label: "expression", get: d => d.occurrence.expressionText },
        type: { label: "type", get: d => d.occurrence.expressionType },
        variableType: { label: "type", get: d => d.occurrence.variableType },
        variableKind: { label: "variableKind", get: d => d.occurrence.variableKind, localized: true },
        variableValue: { label: "value", get: d => d.occurrence.variableValue },
        index: { label: "index", get: d => d.occurrence.index },
        binderInfo: { label: "binderInfo", get: d => d.occurrence.binderInfo, localized: true },
        binderKind: { label: "binderKind", get: d => d.occurrence.binderKind, localized: true },
        level: { label: "level", get: d => universe(d.occurrence.level) },
        leanName: { label: "leanName", get: d => d.occurrence.leanName || d.entity?.leanName || d.occurrence.headConst },
        declarationKind: { label: "declarationKind", get: d => d.entity?.declaration?.kind, localized: true },
        declarationType: { label: "declarationType", get: d => d.entity?.declaration?.type },
        argumentCount: { label: "argumentCount", get: d => d.occurrence.rawArgumentCount },
        literal: { label: "literal", get: d => d.occurrence.value },
        ownerType: { label: "ownerType", get: d => d.occurrence.typeName },
        fieldIndex: { label: "fieldIndex", get: d => d.occurrence.index },
    };

    const fallbackMessages = {
        zh: {
            "title.constant": "常量", "title.theorem": "定理", "title.expression": "表达式",
            "title.freeVariable": "自由变量", "title.boundVariable": "绑定变量", "title.binder": "绑定子",
            "title.unknownVariable": "未知变量", "title.universe": "类型宇宙", "title.localDefinition": "局部定义",
            "title.lambda": "λ函数", "title.implication": "蕴涵式", "title.forall": "全称量词",
            "title.exists": "存在量词", "title.number": "数字", "title.string": "字符串",
            "title.projection": "投影", "title.application": "应用", "title.operator": "运算符",
            "title.relation": "关系", "title.wrapper": "包装器",
            "field.display": "显示名称", "field.literal": "内容", "field.expression": "表达式",
            "field.type": "类型", "field.variableKind": "变量类别", "field.value": "定义值",
            "field.index": "de Bruijn 索引", "field.binderInfo": "绑定方式", "field.binderKind": "绑定所属表达式",
            "field.level": "宇宙层级", "field.leanName": "Lean 中的声明名",
            "field.declarationKind": "声明类别", "field.declarationType": "声明类型",
            "field.argumentCount": "参数数量", "field.ownerType": "所属类型", "field.fieldIndex": "字段索引",
            "field.rawData": "原始数据", "empty": "暂无可展示的信息",
            "value.definition": "定义", "value.theorem": "定理", "value.axiom": "公理",
        },
        en: {
            "title.constant": "Constant", "title.theorem": "Theorem", "title.expression": "Expression",
            "title.freeVariable": "Free variable", "title.boundVariable": "Bound variable", "title.binder": "Binder",
            "title.unknownVariable": "Unknown variable", "title.universe": "Type universe", "title.localDefinition": "Local definition",
            "title.lambda": "Lambda", "title.implication": "Implication", "title.forall": "Forall",
            "title.exists": "Exists", "title.number": "Number", "title.string": "String",
            "title.projection": "Projection", "title.application": "Application", "title.operator": "Operator",
            "title.relation": "Relation", "title.wrapper": "Wrapper",
            "field.display": "Display name", "field.literal": "Content", "field.expression": "Expression",
            "field.type": "Type", "field.variableKind": "Variable kind", "field.value": "Value",
            "field.index": "de Bruijn index", "field.binderInfo": "Binder info", "field.binderKind": "Binder expression",
            "field.level": "Universe level", "field.leanName": "Lean name",
            "field.declarationKind": "Declaration kind", "field.declarationType": "Declaration type",
            "field.argumentCount": "Argument count", "field.ownerType": "Owner type", "field.fieldIndex": "Field index",
            "field.rawData": "Raw data", "empty": "No information available",
            "value.definition": "Definition", "value.theorem": "Theorem", "value.axiom": "Axiom",
        },
    };

    function pageTranslations() {
        if (window.PS4HTMLExpressionTranslations &&
                Object.keys(window.PS4HTMLExpressionTranslations).length) {
            return window.PS4HTMLExpressionTranslations;
        }
        const node = document.getElementById("ps-expression-ui-data");
        if (!node) return {};
        try {
            const parsed = JSON.parse(node.textContent || "{}");
            window.PS4HTMLExpressionTranslations = parsed;
            return parsed;
        } catch (_) {
            return {};
        }
    }

    function render(data, translations, technical, options = {}) {
        translations = translations && Object.keys(translations).length
            ? translations : pageTranslations();
        const language = document.documentElement.dataset.language || document.documentElement.dataset.defaultLanguage || "en";
        const rawMessages = translations[language] || translations.zh || translations;
        // Page data normally uses the short keys (for example
        // `title.constant`), while older generated pages may still carry the
        // full i18n keys (`expression.title.constant`) or a nested expression
        // namespace. Accept all forms so stale generated data cannot expose
        // translation keys to readers.
        const messages = rawMessages.expression && typeof rawMessages.expression === "object"
            ? {...rawMessages, ...rawMessages.expression} : rawMessages;
        const fallback = fallbackMessages[language] || fallbackMessages.en;
        const tr = (key) => messages[key] || messages[`expression.${key}`] ||
            fallback[key] || fallback[`expression.${key}`] || key.split(".").pop();
        const tooltip = document.createElement("aside");
        tooltip.className = "ps-expression-tooltip";
        if (options.embedded) tooltip.classList.add("is-embedded");
        tooltip.setAttribute("role", "tooltip");
        const category = classify(data);
        const title = document.createElement("strong");
        title.textContent = tr(`title.${category}`);
        tooltip.append(title);
        const list = document.createElement("ul");
        list.className = "ps-expression-fields";
        let visible = 0;
        for (const key of definitions[category]) {
            const field = fields[key];
            let value = field.get(data);
            if (value === null || value === undefined || value === "") continue;
            if (field.localized) {
                value = messages[`value.${value}`] || messages[`expression.value.${value}`] ||
                    fallback[`value.${value}`] || value;
            }
            const item = document.createElement("li");
            const label = document.createElement("span");
            label.className = "ps-expression-field-label";
            label.textContent = tr(`field.${field.label}`);
            const content = document.createElement("span");
            content.className = "ps-expression-field-value";
            content.textContent = String(value);
            item.append(label, content);
            list.append(item);
            visible++;
        }
        if (!visible) {
            const item = document.createElement("li");
            item.className = "ps-expression-empty";
            item.textContent = tr("empty");
            list.append(item);
        }
        tooltip.append(list);
        if (technical) {
            const raw = document.createElement("section");
            raw.className = "ps-expression-raw";
            const heading = document.createElement("span");
            heading.className = "ps-expression-raw-heading";
            heading.textContent = tr("field.rawData");
            const pre = document.createElement("pre");
            pre.textContent = JSON.stringify(data, null, 2);
            raw.append(heading, pre);
            tooltip.append(raw);
        }
        return tooltip;
    }

    window.PS4HTMLExpressionTooltip = { render };
})();
