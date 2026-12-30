# tools/build/remap-runtime/tests/build/remap_runtime_build_command_mutation_test.py
"""The command line: what is refused, what is run, what is answered.

Covers: Refused, Dispatch, Outcomes.
"""

import contextlib
import io
import json
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch

from remap_runtime_build_owned_mutation_support import BUILD, OwnedCase

ENTRIES = (
    "source_controls",
    "dependency_ready",
    "compile_owned",
    "compile_owned_and_prepare",
    "compile_owned_prepare_and_sign",
    "compile_owned_prepare_sign_and_export",
    "compile_owned_prepare_sign_and_package",
    "observe_products",
    "preflight",
)
CREDENTIALS = [
    "--signing-identity",
    "id",
    "--signing-keychain",
    "chain",
    "--signing-public-leaf",
    "leaf",
]
COMPILED = "PASS unsigned actual owned four-target compilation; signing and activation unqualified"
PREPARED = "PASS retained unsigned runtime snapshot; native shipping and installation unqualified"
SIGNED = (
    "PASS fixed signed runtime snapshot; shipping, installation and live authentication unqualified"
)


class Case(OwnedCase):
    def setUp(self):
        super().setUp()
        self.calls = []
        self.outcome = None
        self.error = None
        for name in ENTRIES:
            patcher = patch.object(BUILD, name, self.entry(name))
            patcher.start()
            self.addCleanup(patcher.stop)

    def entry(self, name):
        def run(*arguments, **options):
            self.calls.append((name, arguments, options))
            if self.error:
                raise self.error
            return self.outcome

        return run

    def main(self, *flags):
        self.out, self.err = io.StringIO(), io.StringIO()
        with contextlib.redirect_stdout(self.out), contextlib.redirect_stderr(self.err):
            return BUILD.main(["repo", str(self.owner), *flags])

    def lines(self, stream):
        return stream.getvalue().splitlines()

    @property
    def receipt(self):
        return self.owner / "owned-build-refusal.json"


class Refused(Case):
    def conflicting(self, *flags):
        self.assertEqual(self.main(*flags), 1, flags)
        self.assertEqual(self.calls, [], flags)
        self.assertEqual(
            self.lines(self.err)[-1],
            "Owned runtime refusal detail: Conflicting owned preparation modes",
        )
        self.assertEqual(json.loads(self.receipt.read_text())["code"], "invalid_budget")
        self.receipt.unlink()

    def test_two_modes_at_once_are_refused(self):
        modes = (
            ["--preflight"],
            ["--ready"],
            ["--compile-owned"],
            ["--prepare-owned"],
            ["--sign-owned"],
            ["--export-owned"],
            ["--package-owned", "--lua-build", "lua"],
            ["--source-controls"],
            ["--observe-products", "tree"],
        )
        for index, first in enumerate(modes):
            for second in modes[index + 1 :]:
                self.conflicting(*first, *second)

    def test_an_upstream_needs_a_compiling_mode(self):
        for mode in ([], ["--ready"], ["--preflight"], ["--source-controls"]):
            self.conflicting(*mode, "--upstream", "tree")
        self.conflicting("--observe-products", "tree", "--upstream", "tree")

    def test_each_credential_needs_a_signing_mode(self):
        for index in (0, 2, 4):
            for mode in ([], ["--compile-owned"], ["--prepare-owned"]):
                self.conflicting(*mode, *CREDENTIALS[index : index + 2])

    def test_the_lua_build_goes_with_packaging_only(self):
        self.conflicting("--package-owned")
        self.conflicting("--sign-owned", "--lua-build", "lua")
        self.conflicting("--lua-build", "lua")

    def test_a_refusal_leaves_a_receipt_that_claims_nothing(self):
        self.error = BUILD.BASE.NativeBuildError("source_identity", "Changed input")
        self.assertEqual(self.main("--compile-owned"), 1)
        self.assertEqual(
            json.loads(self.receipt.read_text()),
            {
                "schema": 1,
                "status": "refused",
                "code": "source_identity",
                "native_capture_executed": False,
                "installation_executed": False,
                "signing_executed": False,
                "auth_executed": False,
            },
        )
        self.assertEqual(
            self.lines(self.err),
            [
                "Owned runtime compilation refused: source_identity",
                "Owned runtime refusal detail: Changed input",
            ],
        )
        self.assertEqual(self.out.getvalue(), "")

    def test_an_earlier_receipt_is_never_replaced(self):
        self.receipt.write_text("earlier")
        self.error = BUILD.BASE.NativeBuildError("inventory", "No")
        self.assertEqual(self.main("--compile-owned"), 1)
        self.assertEqual(self.receipt.read_text(), "earlier")

    def test_an_unusable_owner_still_answers_the_refusal(self):
        self.owner.chmod(0o755)
        self.error = BUILD.BASE.NativeBuildError("owner_mode", "No")
        self.assertEqual(self.main("--compile-owned"), 1)
        self.assertFalse(self.receipt.exists())
        self.assertEqual(self.lines(self.err)[-1], "Owned runtime refusal detail: No")

    def test_a_preparing_mode_says_the_preparation_did_not_happen(self):
        self.error = BUILD.BASE.NativeBuildError("deadline", "Late")
        expected = (
            "Owned runtime compilation incomplete; unsigned preparation not completed: deadline"
        )
        for flag in ("--prepare-owned", "--sign-owned", "--export-owned"):
            with self.subTest(flag=flag):
                self.assertEqual(self.main(flag), 1)
                self.assertEqual(self.lines(self.err)[0], expected)


class Dispatch(Case):
    def one(self, name, *flags):
        self.assertEqual(self.main(*flags), 0, self.err.getvalue())
        self.assertEqual([call[0] for call in self.calls], [name])
        return self.calls[0][1], self.calls[0][2]

    def test_no_mode_and_preflight_only_prepare_dependencies(self):
        for flags in ([], ["--preflight"]):
            self.calls = []
            arguments, options = self.one("preflight", *flags)
            self.assertEqual((arguments, options), ((Path("repo"), self.owner, 300), {}))
            self.assertEqual(self.out.getvalue(), "")

    def test_the_hosted_runner_flag_overrides_the_budget(self):
        arguments, _ = self.one("preflight", "--budget", "7", "--hosted-runner-budget")
        self.assertEqual(arguments[2], 3600)
        self.calls = []
        arguments, _ = self.one("preflight", "--budget", "7")
        self.assertEqual(arguments[2], 7)

    def test_the_source_controls_print_their_pass_line_exactly(self):
        arguments, _ = self.one("source_controls", "--source-controls")
        self.assertEqual(arguments, (Path("repo"), self.owner, 300))
        self.assertEqual(self.out.getvalue(), BUILD.SOURCE_CONTROL_PASS)

    def test_readiness_claims_no_compilation(self):
        arguments, _ = self.one("dependency_ready", "--ready")
        self.assertEqual(arguments, (Path("repo"), self.owner, 300))
        self.assertEqual(
            self.lines(self.out),
            ["PASS fixed owned build dependencies; source and compilation unexecuted"],
        )

    def test_the_default_compilation_receives_the_upstream(self):
        arguments, _ = self.one("compile_owned", "--compile-owned", "--upstream", "tree")
        self.assertEqual(arguments, (Path("repo"), self.owner, 300, Path("tree")))
        self.assertEqual(self.lines(self.out), [COMPILED])

    def test_observation_reads_the_named_tree_with_this_repository(self):
        arguments, options = self.one("observe_products", "--observe-products", "tree")
        self.assertEqual(arguments, (Path("tree"), self.owner))
        self.assertEqual(options, {"repository": Path("repo")})
        self.assertEqual(
            self.lines(self.out),
            ["PASS observed native products=4 architectures=2; signing and activation unqualified"],
        )


class Outcomes(Case):
    def result(self, **outcomes):
        values = dict.fromkeys(("preparation", "signing", "packaging", "distribution"))
        self.outcome = SimpleNamespace(**{**values, **outcomes})

    def signing_credentials(self, options):
        self.assertEqual(
            (options["identity"], options["keychain"], options["public_leaf"]),
            ("id", Path("chain"), Path("leaf")),
        )

    def test_preparation_alone(self):
        self.result()
        self.assertEqual(self.main("--prepare-owned", "--upstream", "tree"), 0)
        self.assertEqual(self.calls[0][1], (Path("repo"), self.owner, 300, Path("tree")))
        self.assertEqual(self.lines(self.out), [COMPILED, PREPARED])

    def test_a_refused_preparation_fails_every_preparing_mode(self):
        self.result(preparation=BUILD.PreparationFailure("inventory"))
        for flag in ("--prepare-owned", "--sign-owned", "--export-owned"):
            with self.subTest(flag=flag):
                self.assertEqual(self.main(flag), 2)
                self.assertEqual(self.lines(self.out), [COMPILED])
                self.assertEqual(
                    self.lines(self.err), ["Unsigned runtime preparation refused: inventory"]
                )

    def test_signing_and_export_receive_the_credentials(self):
        self.result()
        for flag, name, last in (
            ("--sign-owned", "compile_owned_prepare_and_sign", SIGNED),
            (
                "--export-owned",
                "compile_owned_prepare_sign_and_export",
                "PASS TEST-ONLY runtime distribution; shipping, installation and authentication"
                " unqualified",
            ),
        ):
            with self.subTest(flag=flag):
                self.calls = []
                self.assertEqual(self.main(flag, *CREDENTIALS, "--upstream", "tree"), 0)
                self.assertEqual(self.calls[0][0], name)
                self.assertEqual(self.calls[0][1], (Path("repo"), self.owner, 300, Path("tree")))
                self.signing_credentials(self.calls[0][2])
                self.assertEqual(self.lines(self.out)[-1], last)
                self.assertIn(SIGNED, self.lines(self.out))

    def test_a_refused_signature_or_export_fails(self):
        self.result(signing=BUILD.SigningFailure("identity_changed"))
        for flag in ("--sign-owned", "--export-owned"):
            self.assertEqual(self.main(flag), 2)
            self.assertEqual(self.lines(self.out), [COMPILED, PREPARED])
            self.assertEqual(self.lines(self.err), ["Runtime signing refused: identity_changed"])
        self.result(distribution=BUILD.DistributionFailure("unsafe_path"))
        self.assertEqual(self.main("--export-owned"), 2)
        self.assertEqual(self.lines(self.out), [COMPILED, PREPARED, SIGNED])
        self.assertEqual(self.lines(self.err), ["Runtime distribution refused: unsafe_path"])

    def package(self):
        return self.main("--package-owned", "--lua-build", "lua", *CREDENTIALS, "--upstream", "t")

    def test_packaging_passes_only_without_any_refusal(self):
        self.result()
        self.assertEqual(self.package(), 0)
        name, arguments, options = self.calls[0]
        self.assertEqual(name, "compile_owned_prepare_sign_and_package")
        self.assertEqual(arguments, (Path("repo"), self.owner, 300, Path("t")))
        self.assertEqual(options["lua_build"], Path("lua"))
        self.signing_credentials(options)
        self.assertEqual(
            self.lines(self.out),
            ["PASS native validated packaged products; installation and capture unqualified"],
        )

    def test_every_refused_stage_is_named(self):
        failures = {
            "preparation": BUILD.PreparationFailure("a"),
            "signing": BUILD.SigningFailure("b"),
            "packaging": BUILD.ProductionFailure("c"),
        }
        for stage, failure in failures.items():
            with self.subTest(stage=stage):
                self.result(**{stage: failure})
                self.assertEqual(self.package(), 2)
                self.assertEqual(self.out.getvalue(), "")
                self.assertEqual(
                    self.lines(self.err),
                    ["Protected runtime packaging refused: %s=%s" % (stage, failure.code)],
                )
        self.result(**failures)
        self.assertEqual(self.package(), 2)
        self.assertEqual(
            self.lines(self.err),
            ["Protected runtime packaging refused: preparation=a, signing=b, packaging=c"],
        )


if __name__ == "__main__":
    unittest.main()
