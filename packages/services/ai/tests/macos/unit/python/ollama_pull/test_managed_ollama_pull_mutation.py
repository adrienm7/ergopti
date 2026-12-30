# packages/services/ai/tests/macos/unit/python/ollama_pull/test_managed_ollama_pull_mutation.py

"""Pin the pull's output lines, retirement proof and refusal receipt."""

import contextlib
import io
import json
import types
import unittest
from unittest import mock

from pull_support import NONCE, PULL, Time, refusal_proof
from tools.lib.paths import repo


# =======================================
# ===== 2) Progress lines and words =====
# =======================================


class VocabularyTests(unittest.TestCase):
    def test_bytes_are_summed_per_layer_and_clamped(self):
        layers = {}
        frame = {"digest": "a", "completed": 40, "total": 100}
        self.assertEqual(PULL.pull_bytes_line(layers, frame), "OLLAMA_PULL_BYTES 40 100")
        frame = {"digest": "b", "completed": 12, "total": 10}
        self.assertEqual(PULL.pull_bytes_line(layers, frame), "OLLAMA_PULL_BYTES 50 110")
        frame = {"digest": "a", "completed": 100, "total": 100}
        self.assertEqual(PULL.pull_bytes_line(layers, frame), "OLLAMA_PULL_BYTES 110 110")
        frame = {"completed": 1, "total": 2}
        self.assertEqual(PULL.pull_bytes_line(layers, frame), "OLLAMA_PULL_BYTES 111 112")
        frame = {"digest": "", "completed": 2, "total": 2}
        self.assertEqual(PULL.pull_bytes_line(layers, frame), "OLLAMA_PULL_BYTES 112 112")

    def test_status_words(self):
        cases = {
            "pulling manifest": "pulling_manifest",
            "verifying sha256 digest": "verifying_digest",
            "writing manifest": "writing_manifest",
            "removing unused layers": "removing_unused_layers",
            "pulling 0123abc": "pulling_layer",
            "couldn't remove unused layers: /private": "unused_layers_not_removed",
            "success": "other",
            "pulling": "other",
        }
        for status, word in cases.items():
            with self.subTest(status=status):
                self.assertEqual(PULL.status_word(status), word)

    def test_error_classes(self):
        cases = {
            "Digest Mismatch": "digest_mismatch",
            "no space left on device": "no_space",
            "not enough space on the disk": "no_space",
            "permission denied": "permission_denied",
            "context canceled": "cancelled",
            "max retries exceeded": "max_retries",
            "pull model manifest: context deadline exceeded": "timeout",
            "pull model manifest: i/o timeout": "timeout",
            "x509: certificate signed by unknown authority": "certificate",
            "TLS handshake failure": "certificate",
            "dial tcp: lookup: no such host": "dns",
            "connect: connection refused": "connection",
            "read: connection reset by peer": "connection",
            "unexpected EOF": "connection",
            "429 Too Many Requests": "rate_limited",
            "pull model manifest: file does not exist": "manifest",
            "file does not exist": "not_found",
            "something else": "other",
        }
        for error, word in cases.items():
            with self.subTest(error=error):
                self.assertEqual(PULL.error_class(error), word)

    def test_error_classes_replay_the_shared_vectors(self):
        """OLL-01: Windows and Linux name the same class for the same message."""
        vectors = repo(
            "ergoptia.shared", "tests", "corpus", "llm", "ollama_pull_error_vectors.json"
        )
        cases = json.loads(vectors.read_text("utf-8"))["cases"]
        self.assertGreater(len(cases), 0)
        for case in cases:
            with self.subTest(case=case["id"]):
                self.assertEqual(PULL.error_class(case["message"]), case["class"])


# ======================
# ===== 3) execute =====
# ======================


class Work:
    """A pull owner whose daemon answers are scripted."""

    def __init__(self, clock, *, result=True, error=None, answers=(True,)):
        self.clock, self.result, self.error = clock, result, error
        self.answers = list(answers)
        self.submitted = self.request_finished = False
        self.retired = False
        self.admitted, self.listener, self.operation = True, {}, "op"
        self.session = {"source_commit": "s", "binary_sha256": "b", "asset_sha256": "a"}
        self.pulls, self.retirements = [], []
        self.finishes = True

    @property
    def pending(self):
        return self.submitted and not self.retired

    def pull(self, model, emit, timeout):
        self.pulls.append((model, emit, timeout))
        self.submitted = True
        self.request_finished = self.finishes
        if self.error is not None:
            raise self.error
        return self.result

    def retirement(self, timeout):
        self.retirements.append(timeout)
        answer = self.answers.pop(0) if self.answers else False
        if isinstance(answer, BaseException):
            raise answer
        self.retired = answer
        return answer


class ExecuteTests(unittest.TestCase):
    def setUp(self):
        self.clock = Time()
        patcher = mock.patch.object(PULL, "time", self.clock)
        patcher.start()
        self.addCleanup(patcher.stop)
        self.cancellation = PULL.Cancellation()
        self.published, self.emitted, self.factory = [], [], []

    def execute(self, work, **keywords):
        def factory(*values):
            self.factory.append(values)
            if isinstance(work, BaseException):
                raise work
            return work

        receipt = types.SimpleNamespace(publish=self.published.append)
        return PULL.execute(
            {"model": "m", "nonce": "n"},
            owner_factory=factory,
            idle_timeout=2.0,
            maximum_bytes=7,
            deadline=1234.0,
            retirement_timeout=0.25,
            cancellation=self.cancellation,
            emit=self.emitted.append,
            private_receipt=receipt,
            **keywords,
        )

    def proof(self, **changes):
        expected = {
            "version": 1,
            "nonce": "n",
            "state": "retired",
            "worker_status": 0,
            "source_admitted": True,
            "listener_bound": True,
            "request_reaped": True,
            "daemon_operation_retired": True,
            "operation": "op",
            "source_commit": "s",
            "binary_sha256": "b",
            "asset_sha256": "a",
        }
        expected.update(changes)
        return expected

    def test_successful_pull_is_retired_and_published(self):
        work = Work(self.clock)
        order = []
        status = self.execute(
            work,
            before_submit=lambda owner: order.append((owner, list(work.pulls))),
            on_completion=lambda proof: order.append((dict(proof), list(self.published))),
        )
        self.assertEqual(status, 0)
        self.assertEqual(self.factory, [({"model": "m", "nonce": "n"}, 1234.0, 2.0, 7)])
        self.assertEqual(order, [(work, []), (self.proof(), [])])
        self.assertEqual((work.pulls[0][0], work.pulls[0][2]), ("m", None))
        self.assertEqual(work.retirements, [0.25])
        self.assertEqual(self.published, [self.proof()])
        self.assertEqual(self.emitted, [])
        self.assertTrue(self.cancellation.retiring)

    def test_unsuccessful_pull_returns_1_and_names_the_outcome(self):
        work = Work(self.clock, result=False)
        self.assertEqual(self.execute(work), 1)
        self.assertEqual(self.emitted, [{"outcome": "unknown"}])
        self.assertEqual(self.published, [self.proof(worker_status=1)])
        work = Work(self.clock, result=False)
        work.outcome = "error_row"
        self.execute(work)
        self.assertEqual(self.emitted[-1], {"outcome": "error_row"})

    def test_factory_failure_retires_with_nothing_submitted(self):
        for error, status in ((RuntimeError(), 78), (PULL.Cancelled(), 130)):
            with self.subTest(status=status):
                self.published.clear()
                self.assertEqual(self.execute(error), status)
                self.assertEqual(
                    self.published,
                    [
                        self.proof(
                            worker_status=status,
                            source_admitted=False,
                            listener_bound=False,
                            operation="",
                            source_commit="",
                            binary_sha256="",
                            asset_sha256="",
                        )
                    ],
                )

    def test_earlier_cancellation_prevents_submission(self):
        work = Work(self.clock)
        work.admitted, work.listener = False, None
        self.cancellation.requested = True
        self.assertEqual(self.execute(work), 130)
        self.assertEqual((work.pulls, work.retirements), ([], []))
        self.assertEqual(
            self.published,
            [
                self.proof(
                    worker_status=130,
                    source_admitted=False,
                    listener_bound=False,
                    operation="",
                )
            ],
        )

    def test_failed_and_cancelled_pulls_still_retire(self):
        for error, status in ((ValueError(), 78), (PULL.Cancelled(), 130)):
            with self.subTest(status=status):
                self.published.clear()
                self.assertEqual(self.execute(Work(self.clock, error=error)), status)
                self.assertEqual(self.published, [self.proof(worker_status=status)])

    def test_failure_while_naming_the_outcome_is_an_owner_failure(self):
        def broken(progress):
            raise OSError()

        self.emitted = types.SimpleNamespace(append=broken)
        self.assertEqual(self.execute(Work(self.clock, result=False)), 78)
        self.assertEqual(self.published, [self.proof(worker_status=78)])

    def test_uncaught_interruption_still_publishes_a_failed_status(self):
        with self.assertRaises(KeyboardInterrupt):
            self.execute(Work(self.clock, error=KeyboardInterrupt()))
        self.assertEqual(self.published, [self.proof(worker_status=78)])

    def pending(self, **changes):
        return self.proof(state="pending", worker_status=78, **changes)

    def test_retirement_polls_until_its_own_clock_ends(self):
        work = Work(self.clock, answers=())
        stops = []
        self.assertEqual(self.execute(work, on_retirement_clock=stops.append), 78)
        self.assertEqual(stops, [1000.25])
        self.assertEqual(len(work.retirements), 3)
        for observed, expected in zip(work.retirements, (0.25, 0.15, 0.05)):
            self.assertAlmostEqual(observed, expected)
        for observed, expected in zip(self.clock.sleeps, (0.1, 0.1, 0.05)):
            self.assertAlmostEqual(observed, expected)
        self.assertEqual(self.published, [self.pending(daemon_operation_retired=False)])

    def test_retirement_stops_at_the_first_confirmation(self):
        work = Work(self.clock, answers=(False, True))
        self.assertEqual(self.execute(work), 0)
        self.assertEqual(len(work.retirements), 2)
        self.assertEqual(self.clock.sleeps, [0.1])

    def test_no_poll_once_the_clock_is_exhausted(self):
        work = Work(self.clock)

        def late(stop):
            self.clock.now = stop

        self.assertEqual(self.execute(work, on_retirement_clock=late), 78)
        self.assertEqual(work.retirements, [])

    def test_retirement_failures_keep_the_operation_pending(self):
        def broken(stop):
            raise OSError()

        for work, keywords in (
            (Work(self.clock, answers=(OSError(),)), {}),
            (Work(self.clock), {"on_retirement_clock": broken}),
        ):
            self.published.clear()
            self.assertEqual(self.execute(work, **keywords), 78)
            self.assertEqual(self.published, [self.pending(daemon_operation_retired=False)])

    def test_unreaped_request_is_pending_even_when_retired(self):
        work = Work(self.clock)
        work.finishes = False
        self.assertEqual(self.execute(work), 78)
        self.assertEqual(self.published, [self.pending(request_reaped=False)])

    def test_submitted_work_no_longer_pending_is_not_assumed_retired(self):
        work = Work(self.clock)
        work.retired = True
        self.assertEqual(self.execute(work), 78)
        self.assertEqual(work.retirements, [])
        self.assertEqual(self.published, [self.pending(daemon_operation_retired=False)])


# =======================================
# ===== 4) Refusal receipt and main =====
# =======================================


class RefusalReceiptTests(unittest.TestCase):
    def test_publishes_a_retired_refusal_once(self):
        published = []
        receipt = types.SimpleNamespace(published=False, publish=published.append)
        PULL.publish_pre_dispatch_refusal(receipt, NONCE, 78)
        self.assertEqual(published, [refusal_proof(78)])
        receipt.published = True
        PULL.publish_pre_dispatch_refusal(receipt, NONCE, 78)
        self.assertEqual(len(published), 1)

    def test_publication_failure_is_reported_not_raised(self):
        def fail(value):
            raise OSError("/private")

        receipt = types.SimpleNamespace(published=False, publish=fail)
        errors = io.StringIO()
        with contextlib.redirect_stderr(errors):
            PULL.publish_pre_dispatch_refusal(receipt, NONCE, 78)
        self.assertRegex(
            errors.getvalue(),
            r"\AManaged Ollama pull refusal receipt was not published: OSError at .+ fail.*\.\n\Z",
        )
        self.assertNotIn("/private", errors.getvalue())


if __name__ == "__main__":
    unittest.main()
