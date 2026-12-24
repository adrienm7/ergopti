"""The native Ollama producer on any host: Go, Xcode and signing are faked. Part: hooks."""

import json
import unittest

from build_macos_managed_ollama_mutation_support import (
    BRIDGE,
    CAPABILITY_SOURCE,
    CONTRACT_PATH,
    HEADER,
    IMPORT_LINE,
    PATCHED,
    PRODUCER,
    UPSTREAM,
    Base,
    sha,
)


class Hooks(Base):
    def setUp(self):
        super().setUp()
        self.source = self.tmp / "source"
        self.repository = self.tmp / "repository"
        for name, body in UPSTREAM.items():
            self.put("source/" + name, HEADER + body)
        self.put("source/go.mod", "module x\n")
        self.put(f"repository/{BRIDGE}/bridge.go", "package ergoptinativehttp\n")
        self.put("repository/data/policy.json", "{}")
        self.put("repository/extra/tool.py", "pass\n")
        self.contract = {
            "schema_version": 1,
            "upstream_preimages": {
                name: sha((self.source / name).read_bytes()) for name in [*UPSTREAM, "go.mod"]
            },
            "request_hook_paths": list(UPSTREAM),
            "source_fingerprint_paths": [
                f"{BRIDGE}/bridge.go",
                "data/policy.json",
                "extra/tool.py",
            ],
        }

    def apply(self):
        self.put("repository/" + CONTRACT_PATH, json.dumps(self.contract))
        return PRODUCER.apply_hooks(self.source, self.repository)

    def test_reviewed_hooks_and_bridge(self):
        hashes = self.apply()
        self.assertEqual(set(hashes), set(UPSTREAM))
        for name, body in PATCHED.items():
            text = (self.source / name).read_text()
            self.assertEqual(text, HEADER + IMPORT_LINE + body, name)
            self.assertEqual(hashes[name], sha(text.encode()))
        package = self.source / "internal/ergoptinativehttp"
        self.assertEqual(sorted(p.name for p in package.iterdir()), ["bridge.go", "policy.json"])
        self.assertEqual((package / "bridge.go").read_text(), "package ergoptinativehttp\n")
        self.assertEqual(
            (self.source / "ergopti_native_http_capability.go").read_text(), CAPABILITY_SOURCE
        )

    def test_refusals_edit_nothing(self):
        def untouched(reason):
            self.refused(reason, self.apply)
            for name, body in UPSTREAM.items():
                self.assertEqual((self.source / name).read_text(), HEADER + body)
            self.assertFalse((self.source / "internal").exists())

        self.contract["upstream_preimages"]["go.mod"] = "0" * 64
        untouched("The reviewed upstream source preimage changed: go.mod")
        self.contract["upstream_preimages"]["go.mod"] = sha(b"module x\n")
        self.contract["request_hook_paths"] = list(UPSTREAM)[1:]
        untouched("The canonical native request hook inventory changed")

    def changed(self, name, body, reason):
        self.put("source/" + name, body)
        self.contract["upstream_preimages"][name] = sha((self.source / name).read_bytes())
        self.refused(reason, self.apply)

    def test_each_seam_must_be_unique(self):
        seam = "The reviewed upstream request seam changed"
        self.changed("server/images.go", HEADER, seam)
        self.changed("server/images.go", HEADER + UPSTREAM["server/images.go"] * 2, seam)
        self.put("source/server/images.go", HEADER + UPSTREAM["server/images.go"])
        self.contract["upstream_preimages"]["server/images.go"] = sha(
            (self.source / "server/images.go").read_bytes()
        )
        body = UPSTREAM["transfer/download.go"]
        for wrong in (body.replace("d.client.Do(req)\n", "", 1), body + "d.client.Do(req)\n"):
            self.changed(
                "transfer/download.go",
                HEADER + wrong,
                "The reviewed upstream download request seams changed",
            )

    def test_a_go_source_outside_the_bridge_is_refused(self):
        self.put("repository/other/x.go", "package x\n")
        self.contract["source_fingerprint_paths"] = ["other/x.go"]
        self.refused("The canonical native Go source inventory escaped its owner", self.apply)

    def test_contract_schema(self):
        for version in (2, True, "1", None):
            self.put("repository/" + CONTRACT_PATH, json.dumps({"schema_version": version}))
            self.refused(
                "The canonical native runtime contract is invalid",
                PRODUCER.runtime_contract,
                self.repository,
            )


if __name__ == "__main__":
    unittest.main()
