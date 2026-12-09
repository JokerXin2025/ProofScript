"""A renderer cannot observe a partially replaced module publication."""

import sys
import json
import tempfile
import threading
import unittest
from pathlib import Path
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools/ps4html"))
sys.path.insert(0, str(ROOT / "tools/proofscript"))

from PS4HTML.module_protocol import snapshot_target
from PS4HTML.module_protocol import ModuleBundle
from PS4HTML.engine import render_page, render_module_navigation
from PS4HTML.project import PS4HTMLError
import module_export
import target_manifest


class RenderSnapshotTests(unittest.TestCase):
    def test_module_configuration_extends_library_snapshot(self):
        def declaration(kind, *, wrapper_index=None, arity=0, binder_infos=None):
            return {
                "names": [], "tags": [], "var_name": "", "kind": kind,
                "wrapper_index": wrapper_index, "alias_target": None,
                "templates": [], "default_template": None,
                "calc_symbol": None, "parameter_template": [], "extra": {},
                "arity": arity, "binder_infos": binder_infos or [],
                "parameter_argument_indices": [],
            }

        module = ("Test", "Page")
        bundle = ModuleBundle.__new__(ModuleBundle)
        bundle.library_infos = {
            ("decl", ("Shared", "value")): declaration("concept"),
        }
        bundle.infos = {
            module: {
                ("decl", ("OfNat", "ofNat")): declaration(
                    "wrapper", wrapper_index=1, arity=3,
                    binder_infos=["implicit", "explicit", "instance"]),
            },
        }
        config = bundle.configuration(module)
        self.assertIn("Shared.value", config.declaration_info)
        self.assertEqual(config.registry.unwraps["OfNat.ofNat"].argument, 1)

    def test_render_page_exposes_search_mode_without_embedding_records(self):
        navigation = render_module_navigation([], Path("index.html"), None, "index.html",
                                              declaration_search={
            "enabled": True, "url": ".ProofScript/info/Test.json",
        })
        page = render_page("Test", "", "index.html", navigation, declaration_search={
            "enabled": True, "url": ".ProofScript/info/Test.json",
        })
        self.assertIn('data-declaration-search-enabled="true"', page)
        self.assertIn('data-declaration-search-url=".ProofScript/info/Test.json"', page)
        self.assertNotIn('data-declaration-search-records', page)
        self.assertIn('id="declaration-search-dialog"', page)
        self.assertIn('data-declaration-search-open', page)
        self.assertLess(page.index('data-declaration-search-open'), page.index('data-language="'))
        self.assertIn('aria-controls="declaration-search-dialog"', page)
        self.assertIn('id="declaration-search-input"', page)
        self.assertIn('aria-live="polite"', page)
        self.assertIn('aria-labelledby="declaration-search-title"', page)

    def test_sidebar_receives_enabled_and_disabled_search_modes(self):
        enabled = render_module_navigation(
            [], Path("Test/index.html"), None, "index.html",
            declaration_search={"enabled": True, "url": "../../.ProofScript/info/Test.json"},
        )
        self.assertIn('data-declaration-search-enabled="true"', enabled)
        self.assertIn('data-declaration-search-url="../../.ProofScript/info/Test.json"', enabled)
        disabled = render_module_navigation(
            [], Path("Test/index.html"), None, "index.html",
            declaration_search={"enabled": False, "url": ""},
        )
        self.assertIn('data-declaration-search-enabled="false"', disabled)
        self.assertIn('data-declaration-search-url=""', disabled)

    def test_library_declaration_facts_are_retained_separately_from_configuration(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            info = root / "Test-info.json"
            info.write_text(json.dumps({
                "library": {"package": "Pkg", "library": "Test"},
                "records": [{
                    "identity": {"kind": "decl", "target": ["Test", "value"]},
                    "value": {"names": [], "tags": []},
                    "facts": {"declarationKind": "definition", "declarationType": "Nat"},
                }],
            }))
            target = {"package": "Pkg", "library": "Test", "kind": "library",
                      "info": {"path": "Test-info.json"}}
            with patch("PS4HTML.module_protocol.find_project_root", return_value=root):
                bundle = ModuleBundle(root, target, {})
            key = ("decl", ("Test", "value"))
            self.assertEqual(bundle.library_infos[key], {"names": [], "tags": []})
            self.assertEqual(bundle.library_declaration_facts[key]["declarationKind"], "definition")
            self.assertEqual(bundle.declaration_search_config(Path("Test/index.html")), {
                "enabled": True, "url": "../.ProofScript/Test-info.json",
            })

    def test_module_target_has_disabled_declaration_search(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            with patch("PS4HTML.module_protocol.find_project_root", return_value=root):
                bundle = ModuleBundle(root, {
                    "package": "Pkg", "library": "Test", "kind": "module",
                }, {})
            self.assertEqual(bundle.declaration_search_config(Path("Test/Page.html")), {
                "enabled": False, "url": "",
            })

    def test_library_declaration_facts_are_rejected_when_malformed(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            info = root / "Test-info.json"
            info.write_text(json.dumps({
                "library": {"package": "Pkg", "library": "Test"},
                "records": [{
                    "identity": {"kind": "script", "target": ["Test", "rule"]},
                    "value": {},
                    "facts": {"declarationKind": "definition"},
                }],
            }))
            target = {"package": "Pkg", "library": "Test", "kind": "library",
                      "info": {"path": "Test-info.json"}}
            with patch("PS4HTML.module_protocol.find_project_root", return_value=root):
                with self.assertRaisesRegex(PS4HTMLError, "declaration facts"):
                    ModuleBundle(root, target, {})

    def test_i18n_snapshot_and_bundle_loading(self):
        with tempfile.TemporaryDirectory() as directory:
            workspace = Path(directory)
            root = workspace / ".ProofScript"
            (root / "i18n/Test").mkdir(parents=True)
            (root / "i18n/i18n.json").write_text(json.dumps({"languages": ["en", "zh", "fr"]}))
            (root / "i18n/Test/i18n.json").write_text(json.dumps({
                "module": ["Test", "i18n"],
                "languages": ["en", "zh", "fr"],
                "entries": [
                    {
                        "kind": "title",
                        "label": "demo-title",
                        "translations": [
                            {"lang": "zh", "source": "演示标题", "content": [{"text": {"value": "演示标题"}}]},
                        ],
                    },
                    {
                        "kind": "text",
                        "label": "demo-text",
                        "translations": [
                            {"lang": "zh", "source": "演示正文", "blocks": []},
                        ],
                    },
                ],
            }))
            source = workspace / "source"
            source.mkdir()
            (source / "pages/Test").mkdir(parents=True)
            (source / "pages/Test/Page.json").write_text(json.dumps({
                "module": ["Test", "Page"],
                "source": "Test/Page.lean",
                "info": ".ProofScript/info/Test/Page.json",
                "components": [{"data": {"title": {"value": {"level": 1, "label": "demo-title", "lang": "en", "content": []}}}}],
            }))
            (source / "info/Test").mkdir(parents=True)
            (source / "info/Test/Page.json").write_text(json.dumps({
                "module": ["Test", "Page"],
                "library": {"package": "Pkg", "library": "Test"},
                "records": [],
                "contracts": [],
            }))
            module_export._publish(root, source, ["Test", "Page"], "Pkg", "Test",
                                   "manifests/modules/Test/Page.json", True)
            target_path = target_manifest.publish(root, "Pkg", "Test", "module",
                                                  "Test.Page", ["Test.Page=Test/Page"])
            dest = workspace / "snap"
            with patch("PS4HTML.module_protocol.find_project_root", return_value=workspace):
                target, modules = snapshot_target(target_path, dest)
                bundle = ModuleBundle(dest, target, modules)
            self.assertEqual(bundle.languages, ("en", "zh", "fr"))
            self.assertIn("demo-title", bundle.i18n_title)
            self.assertIn("zh", bundle.i18n_title["demo-title"])
            self.assertIn("demo-text", bundle.i18n_text)
            self.assertIn("zh", bundle.i18n_text["demo-text"])

    def test_publish_and_snapshot_use_same_lock(self):
        with tempfile.TemporaryDirectory() as directory:
            workspace = Path(directory)
            root = workspace / ".ProofScript"
            source = workspace / "source"
            relative = "pages/Test/Page.json"
            manifest = "manifests/modules/Test/Page.json"

            def publish(content):
                source.mkdir(exist_ok=True)
                page = source / relative
                page.parent.mkdir(parents=True, exist_ok=True)
                page.write_text(content)
                info = source / "info/Test/Page.json"
                info.parent.mkdir(parents=True, exist_ok=True)
                info.write_text("{}")
                module_export._publish(root, source, ["Test", "Page"], "Pkg", "Test",
                                       manifest, True)

            publish("old")
            target = target_manifest.publish(root, "Pkg", "Test", "module",
                                              "Test.Page", ["Test.Page=Test/Page"])
            started, release, finished = threading.Event(), threading.Event(), threading.Event()
            errors = []
            original_commit = module_export._commit

            def delayed_commit(*args):
                started.set()
                if not release.wait(10):
                    raise TimeoutError("publication was not released")
                return original_commit(*args)

            def publisher():
                try:
                    with patch.object(module_export, "_commit", delayed_commit):
                        publish("new")
                except Exception as error:
                    errors.append(error)

            def reader():
                try:
                    with patch("PS4HTML.module_protocol.find_project_root", return_value=workspace):
                        snapshot_target(target, workspace / "snapshot")
                except PS4HTMLError as error:
                    errors.append(error)
                finally:
                    finished.set()

            writing = threading.Thread(target=publisher)
            reading = threading.Thread(target=reader)
            writing.start()
            self.assertTrue(started.wait(10))
            try:
                reading.start()
                self.assertFalse(finished.wait(.1), "renderer read a module during publication")
            finally:
                release.set()
                writing.join(10)
                reading.join(10)
            self.assertFalse(writing.is_alive() or reading.is_alive())
            self.assertEqual(len(errors), 1, errors)
            self.assertIsInstance(errors[0], PS4HTMLError)
            self.assertIn("digest mismatch", str(errors[0]))
            # Refreshing the target after publication makes its complete new view readable.
            target_manifest.publish(root, "Pkg", "Test", "module", "Test.Page", ["Test.Page=Test/Page"])
            with patch("PS4HTML.module_protocol.find_project_root", return_value=workspace):
                snapshot_target(target, workspace / "fresh")
            self.assertEqual((workspace / "fresh" / relative).read_text(), "new")


if __name__ == "__main__":
    unittest.main()
