# tools/diagnostics/macos/number-row/tests/number_row_current_test_causal_inputs_mutation_test.py
"""Git blob reading and the current build census, on a small real repository."""

import os
import unittest
from unittest import mock

from number_row_current_test_causal_support import (
    BRIDGE,
    HEAD,
    PRODUCER,
    ROOTS,
    TEST_PATH,
    Refusals,
    WithRepository,
    core,
    git_row,
    subject,
)

BLOB = "1" * 40


class GitInputs(Refusals, WithRepository):
    def setUp(self):
        self.world = self.repository()
        self.repo, self.head = self.world.repo, self.world.head

    def test_reads_exactly_the_named_blobs(self):
        paths = [PRODUCER, TEST_PATH]
        images = subject.git_inputs(self.repo, self.head, paths)
        for path in paths:
            row = git_row(path, self.world.images[path])
            self.assertEqual(images[path], (self.world.images[path], row["git_blob"], "100644"))
        self.assertEqual(set(images), set(paths))

    def test_keeps_a_name_holding_a_tab(self):
        self.world.write("tab\tname", b"x")
        head = self.world.commit()
        self.assertEqual(subject.git_inputs(self.repo, head, ["tab\tname"])["tab\tname"][0], b"x")

    def test_refuses_anything_but_a_full_commit(self):
        for commit in (None, 7, self.head[:39], self.head.upper()):
            with self.subTest(commit=commit):
                self.refused(
                    "full source commit identity required",
                    subject.git_inputs,
                    self.repo,
                    commit,
                    [PRODUCER],
                )
        tree = self.world.git("rev-parse", "HEAD^{tree}").strip()
        self.refused(
            "actual source commit object required",
            subject.git_inputs,
            self.repo,
            tree,
            [PRODUCER],
        )

    def test_refuses_inexact_membership_and_irregular_modes(self):
        membership = "exact committed build input membership required"
        directory = ROOTS[0].rstrip("/")
        for paths in ([PRODUCER, "absent"], [PRODUCER, PRODUCER], [directory]):
            with self.subTest(paths=paths):
                self.refused(membership, subject.git_inputs, self.repo, self.head, paths)
        self.world.git("update-index", "--chmod=+x", PRODUCER)
        self.world.git("commit", "-qm", "x")
        head = self.world.git("rev-parse", "HEAD").strip()
        self.refused(
            "regular current Git input required",
            subject.git_inputs,
            self.repo,
            head,
            [PRODUCER],
        )


class BatchStream(Refusals):
    """The batch answer is parsed strictly; each malformation comes from a fake Git."""

    def read(self, batch, names=("a",)):
        tree = b"".join(f"100644 blob {BLOB}\t{name}\0".encode() for name in names)
        answers = [b"commit\n", tree, batch]
        with mock.patch.object(subject.subprocess, "check_output", side_effect=answers) as git:
            try:
                return subject.git_inputs("repo", HEAD, list(names))
            finally:
                if git.call_count == 3:
                    requests = "".join(BLOB + "\n" for _ in names).encode()
                    self.assertEqual(git.call_args.kwargs["input"], requests)

    def test_reads_consecutive_objects_with_newlines(self):
        entry = f"{BLOB} blob 4\n".encode() + b"a\nb\n\n"
        result = self.read(entry + entry, names=("a", "b"))
        self.assertEqual(result["a"], (b"a\nb\n", BLOB, "100644"))
        self.assertEqual(result["b"], result["a"])

    def test_refuses_a_foreign_header(self):
        for header in (
            f"{BLOB} blob\n",
            f"{BLOB} blob 1 extra\n",
            f"{'2' * 40} blob 1\n",
            f"{BLOB} tree 1\n",
            f"{BLOB} blob x\n",
        ):
            with self.subTest(header=header):
                self.refused(
                    "exact Git batch object identity required",
                    self.read,
                    header.encode() + b"a\n",
                )

    def test_refuses_truncated_unterminated_and_trailing_bytes(self):
        header = f"{BLOB} blob 2\n".encode()
        for batch in (header + b"a", header + b"abX", header + b"ab"):
            with self.subTest(batch=batch):
                self.refused("complete Git object bytes required", self.read, batch)
        self.refused("unexpected trailing Git object bytes", self.read, header + b"ab\nz")


class RegularInput(Refusals):
    def setUp(self):
        self.root = self.folder()
        self.repo = self.root / "repo"
        (self.repo / "d").mkdir(parents=True)
        (self.repo / "d" / "f").write_bytes(b"x")
        (self.root / "g").write_bytes(b"x")
        (self.repo / "link").symlink_to(self.repo / "d" / "f")
        (self.repo / "alias").symlink_to(self.repo / "d", target_is_directory=True)

    def test_returns_the_named_file_under_the_resolved_root(self):
        aliased = self.repo / "d" / ".."
        self.assertEqual(subject.regular_current_input(aliased, "d/f"), self.repo / "d" / "f")

    def test_refuses_links_aliases_folders_and_outsiders(self):
        for path in ("link", "alias/f", "d", "absent", "../g", "d/../d/f"):
            with self.subTest(path=path):
                self.refused(
                    "regular unaliased current source input required",
                    subject.regular_current_input,
                    self.repo,
                    path,
                )


class BuildInputs(Refusals, WithRepository):
    def setUp(self):
        self.world = world = self.repository()
        self.repo = world.repo
        rows = [git_row(path, data) for path, data in world.images.items()]
        record = {**git_row(PRODUCER, world.images[PRODUCER])}
        record["published_source_commit"] = world.head
        self.legacy = {"original_head": world.head, "paths": [dict(row) for row in rows]}
        self.approved = {"approvals": [record]}
        self.build = {"published_source_commit": world.head}
        self.composition = {"paths": rows}
        self.head = world.head

    def inputs(self, repo=None, head=None):
        return subject.current_build_inputs(
            core,
            repo or self.repo,
            head or self.head,
            self.legacy,
            self.approved,
            self.build,
            self.composition,
        )

    def row(self, rows, path=PRODUCER):
        return next(row for row in rows if row["path"] == path)

    def side_commit(self):
        branch = self.world.git("branch", "--show-current").strip()
        self.world.git("checkout", "-qb", "side")
        commit = self.world.commit()
        self.world.git("checkout", "-q", branch)
        return commit

    def test_returns_every_input_with_its_two_commits(self):
        inputs, provenance = self.inputs(self.repo / ".." / "repo")
        self.assertEqual(inputs, self.world.images)
        expected = [
            {**row, "actual_commit": self.head, "reviewed_commit": self.head}
            for row in self.composition["paths"]
        ]
        self.assertEqual(provenance, expected)

    def test_refuses_a_head_that_is_not_the_checkout(self):
        self.world.commit()
        self.refused("current complete-build source commit changed", self.inputs)

    def test_refuses_a_stale_head_before_reading_any_input(self):
        self.world.commit()
        self.row(self.legacy["paths"])["sha256"] = "0" * 64
        self.refused("current complete-build source commit changed", self.inputs)

    def test_asks_ancestry_without_leaking_git_output(self):
        with mock.patch.object(subject.subprocess, "run", wraps=subject.subprocess.run) as run:
            self.inputs()
        ancestry = [call for call in run.call_args_list if "merge-base" in call.args[0]]
        self.assertEqual(len(ancestry), 2)
        self.assertTrue(all(call.kwargs["capture_output"] for call in ancestry))

    def test_refuses_a_head_moved_during_the_read(self):
        real = subject.regular_current_input

        def moving(repo, path):
            self.world.git("commit", "-qm", "later", "--allow-empty")
            return real(repo, path)

        with mock.patch.object(subject, "regular_current_input", moving):
            self.refused("current complete-build source commit changed", self.inputs)

    def test_refuses_a_changed_historical_tuple(self):
        for field, value in (("git_blob", "0" * 40), ("sha256", "0" * 64)):
            row = self.row(self.legacy["paths"])
            kept = row[field]
            row[field] = value
            with self.subTest(field=field):
                self.refused("immutable historical input refused", self.inputs)
            row[field] = kept

    def test_refuses_a_changed_approval_tuple(self):
        for field, value in (("git_blob", "0" * 40), ("sha256", "0" * 64)):
            record = self.approved["approvals"][0]
            kept = record[field]
            record[field] = value
            with self.subTest(field=field):
                self.refused("separately approved genuine source tuple refused", self.inputs)
            record[field] = kept

    def test_refuses_an_unrelated_reviewed_commit(self):
        side = self.side_commit()
        message = "reviewed source commit is not an ancestor"
        self.build["published_source_commit"] = side
        self.refused(message, self.inputs)
        self.build["published_source_commit"] = self.head
        self.approved["approvals"][0]["published_source_commit"] = side
        self.refused(message, self.inputs)

    def test_refuses_a_changed_tracked_census(self):
        self.world.write(ROOTS[1] + "New.swift", b"new")
        self.head = self.world.commit()
        self.refused("complete current tracked target census changed", self.inputs)

    def test_refuses_an_untracked_target_but_allows_folders(self):
        (self.repo / ROOTS[1] / "empty").mkdir()
        self.inputs()
        self.world.write(ROOTS[1] + "empty/New.swift", b"new")
        self.refused("complete current working target census changed", self.inputs)

    def test_refuses_an_irregular_target_member(self):
        member = self.repo / ROOTS[1] / "odd"
        member.symlink_to(self.repo / PRODUCER)
        self.refused("regular current target member required", self.inputs)
        member.unlink()
        os.mkfifo(member)
        self.refused("regular current target member required", self.inputs)

    def test_refuses_an_irregular_target_folder(self):
        directory = self.repo / ROOTS[0]
        moved = self.world.root / "moved"
        directory.rename(moved)
        message = "regular target directory required"
        self.refused(message, self.inputs)
        directory.write_bytes(b"")
        self.refused(message, self.inputs)
        directory.unlink()
        inside = self.repo / "elsewhere"
        moved.rename(inside)
        directory.symlink_to(inside, target_is_directory=True)
        self.refused(message, self.inputs)
        directory.unlink()
        parent = directory.parent
        kept = self.repo / "kept"
        parent.rename(kept)
        (kept / directory.name).mkdir()
        parent.symlink_to(kept, target_is_directory=True)
        self.refused(message, self.inputs)
        parent.unlink()
        (kept / directory.name).rmdir()
        kept.rename(parent)
        for child in list(parent.iterdir()):
            child.rename(self.world.root / child.name)
        parent.rmdir()
        outside = self.world.root / "outside"
        (outside / directory.name).mkdir(parents=True)
        parent.symlink_to(outside, target_is_directory=True)
        self.refused(message, self.inputs)

    def test_refuses_each_drifted_input(self):
        message = "reviewed complete-current source drift refused: " + BRIDGE
        row = self.row(self.composition["paths"], BRIDGE)
        for field, value in (("git_blob", "0" * 40), ("mode", "100755"), ("sha256", "0" * 64)):
            kept = row[field]
            row[field] = value
            with self.subTest(field=field):
                self.refused(message, self.inputs)
            row[field] = kept
        (self.repo / BRIDGE).write_bytes(b"edited")
        self.refused(message, self.inputs)

    def test_refuses_an_input_changed_since_its_review(self):
        self.world.write(BRIDGE, b"later")
        self.head = self.world.commit()
        row = self.row(self.composition["paths"], BRIDGE)
        row.update(git_row(BRIDGE, b"later"))
        self.refused("reviewed complete-current source drift refused: " + BRIDGE, self.inputs)

    def test_refuses_an_item_that_stops_being_regular_after_admission(self):
        message = "reviewed complete-current source drift refused: "
        first = self.composition["paths"][0]["path"]
        outside = self.world.root / "copy"
        outside.write_bytes(self.world.images[first])
        inside = self.repo / "copy"
        inside.write_bytes(self.world.images[first])
        link = self.world.root / "link"
        link.symlink_to(inside)
        link_inside = self.repo / "linked"
        link_inside.symlink_to(inside)
        folder = mock.Mock()
        folder.is_symlink.return_value = False
        folder.is_file.return_value = False
        folder.resolve.return_value = inside
        folder.read_bytes.return_value = self.world.images[first]
        for item in (link_inside, outside, folder):
            with (
                self.subTest(item=item),
                mock.patch.object(subject, "regular_current_input", return_value=item),
            ):
                self.refused(message + first, self.inputs)


if __name__ == "__main__":
    unittest.main()
