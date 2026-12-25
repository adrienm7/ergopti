"""Behaviour of the macOS keylayout generation entry point."""

import os
import sys
import tempfile
import unittest
import zipfile
from pathlib import Path
from unittest import mock

import generator_macos_loader as loader

(generator,) = loader.load_modules("generate_keylayouts")

SOURCE = '<keyboard id="1" name="Ergopti v2.2.1">é★</keyboard>'
RULE = 81
ERROR_RULE = 100


class TemporaryDirectoryTest(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name).resolve()
        self.input = self.root / "input"
        self.output = self.root / "output"
        self.input.mkdir()
        self.output.mkdir()

    def source(self, name: str, content: str = SOURCE) -> Path:
        path = self.input / name
        path.write_text(content, encoding="utf-8")
        return path


class MainTest(TemporaryDirectoryTest):
    def run_main(self, failure=None, **kwargs):
        arguments = {"input_directory": self.input, "output_directory": self.output}
        arguments.update(kwargs)
        with (
            mock.patch.object(
                generator, "generate_bundle_with_all_temp_files", side_effect=failure
            ) as generate,
            mock.patch.object(generator, "show_execution_summary") as summary,
            self.assertLogs("ergopti", level="INFO") as logs,
        ):
            generator.main(**arguments)
        return generate, summary, logs.output

    def test_both_directories_are_required(self):
        for arguments in (
            {},
            {"input_directory": self.input},
            {"output_directory": self.output},
        ):
            with self.subTest(arguments=list(arguments)):
                with self.assertRaisesRegex(
                    ValueError, "^pass the KbdEdit export folder and the bundle output folder$"
                ):
                    generator.main(**arguments)

    def test_every_v0_export_is_processed(self):
        first = self.source("a_v0.keylayout")
        second = self.source("b_v0.keylayout", SOURCE.replace("2.2.1", "3.0.0"))
        self.source("c_v1.keylayout")
        generate, summary, _ = self.run_main()
        calls = sorted(generate.call_args_list, key=str)
        self.assertEqual(
            calls,
            [
                mock.call(
                    kbdedit_file_path=path,
                    version=version,
                    output_directory=self.output,
                    overwrite=False,
                )
                for path, version in ((first, "v2.2.1"), (second, "v3.0.0"))
            ],
        )
        summary.assert_called_once_with(2, 0)

    def test_each_processed_file_is_announced(self):
        self.source("a_v0.keylayout")
        _, _, logs = self.run_main()
        self.assertIn("INFO:ergopti:📂 Processing a_v0.keylayout…", logs)

    def test_a_vanished_export_does_not_hide_the_next_one(self):
        present = self.source("b_v0.keylayout")
        listed = [self.input / "a_v0.keylayout", present]
        with mock.patch.object(Path, "glob", return_value=listed):
            generate, summary, _ = self.run_main()
        self.assertEqual(generate.call_args.kwargs["kbdedit_file_path"], present)
        summary.assert_called_once_with(1, 1)

    def test_a_named_file_is_the_only_one_processed(self):
        self.source("a_v0.keylayout")
        named = self.source("other.keylayout")
        generate, summary, _ = self.run_main(file_name="other.keylayout", overwrite=True)
        generate.assert_called_once_with(
            kbdedit_file_path=named,
            version="v2.2.1",
            output_directory=self.output,
            overwrite=True,
        )
        summary.assert_called_once_with(1, 0)

    def test_relative_directories_are_resolved(self):
        self.source("a_v0.keylayout")
        previous = os.getcwd()
        os.chdir(self.root)
        try:
            generate, _, _ = self.run_main(
                input_directory=Path("input"), output_directory=Path("output")
            )
        finally:
            os.chdir(previous)
        self.assertEqual(generate.call_args.kwargs["output_directory"], self.output)
        self.assertEqual(
            generate.call_args.kwargs["kbdedit_file_path"], self.input / "a_v0.keylayout"
        )

    def test_a_missing_file_counts_as_an_error(self):
        generate, summary, logs = self.run_main(file_name="absent.keylayout")
        generate.assert_not_called()
        summary.assert_called_once_with(0, 1)
        self.assertTrue(any("Source file does not exist" in line for line in logs))

    def test_expected_failures_are_counted_and_do_not_stop_the_run(self):
        self.source("a_v0.keylayout")
        self.source("b_v0.keylayout")
        for error in (OSError("disk"), ValueError("xml"), RuntimeError("tool")):
            with self.subTest(error=type(error).__name__):
                generate, summary, logs = self.run_main(failure=error)
                self.assertEqual(generate.call_count, 2)
                summary.assert_called_once_with(0, 2)
                failures = [line for line in logs if line.startswith("ERROR")]
                self.assertEqual(len(failures), 2)
                self.assertTrue(all(str(error) in line for line in failures))

    def test_one_failure_leaves_the_other_file_processed(self):
        self.source("a_v0.keylayout")
        self.source("b_v0.keylayout")
        _, summary, _ = self.run_main(failure=[OSError("disk"), None])
        summary.assert_called_once_with(1, 1)

    def test_unexpected_failures_propagate(self):
        self.source("a_v0.keylayout")
        with self.assertRaises(KeyError):
            self.run_main(failure=KeyError("bug"))

    def test_the_error_count_starts_from_zero(self):
        generator.logger.error("left over from an earlier run")
        self.assertGreater(generator.get_error_count(), 0)
        with mock.patch.object(generator, "show_execution_summary"):
            generator.main(input_directory=self.input, output_directory=self.output)
        self.assertEqual(generator.get_error_count(), 0)


class GenerateBundleTest(TemporaryDirectoryTest):
    def generate(self, version: str = "v2.2.1 Beta"):
        source = self.source("Ergopti_v0.keylayout")
        self.seen = {}
        real_create_bundle = generator.create_bundle

        def spy(**kwargs):
            self.seen.update(kwargs)
            self.seen["contents"] = [
                p.read_text(encoding="utf-8") for p in kwargs["keylayout_paths"]
            ]
            return real_create_bundle(**kwargs)

        with (
            mock.patch.object(
                generator, "correct_keylayout", side_effect=lambda c, n: f"{c}|base{n}"
            ) as correct,
            mock.patch.object(
                generator, "create_keylayout_ansi", side_effect=lambda c, n: f"{c}|ansi{n}"
            ) as ansi,
            mock.patch.object(
                generator, "create_keylayout_plus", side_effect=lambda c, n: f"{c}|plus{n}"
            ) as plus,
            mock.patch.object(generator, "create_bundle", side_effect=spy),
            self.assertLogs("ergopti", level="INFO") as logs,
        ):
            result = generator.generate_bundle_with_all_temp_files(
                source, version, self.output, False
            )
        self.calls = (correct.call_args_list, ansi.call_args_list, plus.call_args_list)
        self.logs = "\n".join(logs.output)
        return result

    def test_the_four_variants_are_chained_and_numbered(self):
        self.generate()
        base = f"{SOURCE}|base1"
        self.assertEqual(
            self.calls,
            (
                [mock.call(SOURCE, 1)],
                [mock.call(base, 2), mock.call(f"{base}|plus3", 4)],
                [mock.call(base, 3)],
            ),
        )
        self.assertEqual(
            self.seen["contents"],
            [base, f"{base}|ansi2", f"{base}|plus3", f"{base}|plus3|ansi4"],
        )

    def test_temporary_files_are_named_by_version_and_discarded(self):
        self.generate()
        names = [
            f"Ergopti_v2_2_1{suffix}.keylayout" for suffix in ("", "_ANSI", "_plus", "_plus_ANSI")
        ]
        self.assertEqual([p.name for p in self.seen["keylayout_paths"]], names)
        for path in self.seen["keylayout_paths"]:
            self.assertFalse(path.parent.exists())
            self.assertIn(path.name, self.logs)

    def test_bundle_and_zip_locations(self):
        result = self.generate()
        bundle = self.output / "Ergopti_v2.2.1.bundle"
        self.assertEqual(result, self.output / "zipped_bundles" / "Ergopti_v2.2.1.bundle.zip")
        self.assertTrue(zipfile.is_zipfile(result))
        self.assertTrue(bundle.is_dir())
        self.assertEqual(self.seen["version"], "v2.2.1 Beta")

    def test_plus_variants_get_the_plus_logo(self):
        self.generate()
        self.assertEqual(
            [p.name for p in self.seen["logo_paths"]],
            [f"logo_{loader.LAYOUT_SLUG}.icns"] * 2 + [f"logo_{loader.LAYOUT_SLUG}_plus.icns"] * 2,
        )
        self.assertTrue(all(p.is_file() for p in self.seen["logo_paths"]))

    def test_an_existing_zip_folder_is_reused(self):
        self.generate()
        self.assertTrue(self.generate().is_file())

    def test_a_version_without_three_numbers_is_used_whole(self):
        result = self.generate("3.0")
        self.assertEqual(result.name, "Ergopti_3.0.bundle.zip")
        self.assertEqual(self.seen["keylayout_paths"][0].name, "Ergopti_3_0.keylayout")

    def test_layouts_are_read_and_written_as_utf8_whatever_the_host_encoding(self):
        with loader.ascii_default_encoding():
            self.generate()
        self.assertTrue(all("é★" in content for content in self.seen["contents"]))
        self.assertEqual(len(self.seen["contents"]), 4)


class StandaloneImportTest(unittest.TestCase):
    def test_the_script_finds_its_own_imports(self):
        with mock.patch.object(loader, "SOURCE_PATHS", (loader.MACOS_ROOT,)):
            (fresh,) = loader.load_modules("generate_keylayouts")
        self.assertTrue(callable(fresh.create_bundle))
        self.assertNotIn(str(loader.MACOS_ROOT), sys.path)


class HelperTest(TemporaryDirectoryTest):
    def test_log_section_frames_the_title(self):
        with self.assertLogs("ergopti", level="INFO") as logs:
            generator.log_section("abc")
        rule = "=" * (len("📂 abc") + 1)
        self.assertEqual([record.getMessage() for record in logs.records], [rule, "📂 abc", rule])

    def test_logo_paths_follow_the_layout_count(self):
        layouts = [Path("1"), Path("2"), Path("3")]
        default = [Path("d")]
        for empty in (None, []):
            self.assertEqual(
                generator.adjust_logo_paths(empty, layouts, default), [Path("d"), None, None]
            )
        self.assertEqual(default, [Path("d")])
        self.assertEqual(
            generator.adjust_logo_paths(["a", "b", "c", "e"], layouts, default),
            [Path("a"), Path("b"), Path("c")],
        )
        self.assertEqual(
            generator.adjust_logo_paths(["a", "b", "c"], layouts, default),
            [Path("a"), Path("b"), Path("c")],
        )

    def test_overwrite_decision(self):
        absent = self.root / "absent"
        present = self.source("present")
        self.assertTrue(generator.can_overwrite_file(absent, False))
        self.assertTrue(generator.can_overwrite_file(absent, True))
        for overwrite, word in ((True, "Overwriting"), (False, "Skipping")):
            with self.assertLogs("ergopti", level="WARNING") as logs:
                self.assertIs(generator.can_overwrite_file(present, overwrite), overwrite)
            self.assertIn("already exists", logs.output[0])
            self.assertIn(word, logs.output[1])

    def summary(self, processed: int, errors: int, logged: int):
        with (
            mock.patch.object(generator, "get_error_count", return_value=logged),
            self.assertLogs("ergopti", level="DEBUG") as logs,
        ):
            generator.show_execution_summary(processed, errors)
        return logs.records

    def assert_summary(self, records, level: str, width: int, sentence: str):
        self.assertEqual({record.levelname for record in records}, {level})
        messages = [record.getMessage() for record in records]
        rules = ["=" * width] * 3
        self.assertEqual(messages[:3], rules)
        self.assertIn(sentence, messages[3])
        self.assertEqual(messages[4:], rules)

    def test_clean_run_is_reported_as_success(self):
        self.assert_summary(
            self.summary(4, 0, 0),
            "SUCCESS",
            RULE,
            "All files processed successfully: 4 file(s) processed, no errors!",
        )

    def test_exceptions_or_error_logs_are_reported_as_errors(self):
        for errors, logged in ((2, 0), (0, 3)):
            self.assert_summary(
                self.summary(4, errors, logged),
                "ERROR",
                ERROR_RULE,
                f"4 file(s) processed, {errors} error(s) (exceptions), {logged} error log(s).",
            )


if __name__ == "__main__":
    unittest.main()
