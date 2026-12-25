# packages/services/ai/tests/macos/unit/python/serve/test_managed_ollama_serve_readiness_mutation.py

"""Pin the serve owner's start, its API helpers and its readiness."""

import os
import sys
from types import SimpleNamespace
import unittest
from unittest.mock import ANY, Mock, patch

import managed_ollama_serve_fixture as fixture
from managed_ollama_serve_fixture import NOW, ServeCase, subject


# =================================
# =================================
# ======= 1/ Start and API  =======
# =================================
# =================================


class Start(ServeCase):
    def test_starting_publishes_the_authority_of_the_running_image(self):
        owner = self.owner().prepare()
        self.assertIs(owner.start(), owner)
        self.assertTrue(owner._started)
        self.assertTrue(owner.operation.active)
        proof = subject.AUTHORITY.POLICY.authenticate(
            owner.authority.path.read_bytes(),
            owner.session.path.read_bytes(),
            owner.policy.shared,
            os.geteuid(),
        )
        self.assertEqual(proof["listener"], owner.operation.listener)
        self.assertEqual(proof["source_alias"], owner.alias.proof)

    def test_only_a_prepared_owner_starts_and_only_once(self):
        for changes in (
            {"_prepared": False},
            {"_started": True},
            {"_retirement_deadline": 0},
        ):
            owner = self.owner()
            owner.operation = Mock()
            owner.authority = None
            owner._prepared = True
            for name, value in changes.items():
                setattr(owner, name, value)
            with self.subTest(changes=changes), self.refuses("state"):
                owner.start()
            owner.operation.start.assert_not_called()

    def test_a_failed_start_is_not_retried(self):
        owner = self.owner().prepare()
        with patch.object(owner.operation, "start", side_effect=KeyError):
            with self.assertRaises(KeyError):
                owner.start()
        with self.refuses("state"):
            owner.start()


class Responses(ServeCase):
    def setUp(self):
        super().setUp()
        self.held = self.owner()
        self.held._api_acquiring = True

    def test_one_open_helper_at_a_time_and_only_while_acquiring(self):
        first = fixture.FakeResponse({})
        self.assertIs(self.held._register_api_response(first), True)
        with self.refuses("state"):
            self.held._register_api_response(fixture.FakeResponse({}))
        first.close()
        self.assertTrue(self.held._register_api_response(fixture.FakeResponse({})))
        self.held._api_responses[1]["close"]()
        self.held._api_acquiring = False
        with self.refuses("state"):
            self.held._register_api_response(fixture.FakeResponse({}))
        self.assertEqual(len(self.held._api_responses), 2)

    def test_closing_reaches_the_helper_once(self):
        response = fixture.FakeResponse({})
        self.held._register_api_response(response)
        (record,) = self.held._api_responses
        self.assertIs(record["response"], response)
        self.assertEqual(
            (record["attempted"], record["closed"], record["error"]), (False, False, None)
        )
        self.assertIsNone(response.close())
        self.assertIsNone(record["close"]())
        self.assertEqual(response.close_calls, 1)
        self.assertEqual(
            (record["attempted"], record["closed"], record["error"]), (True, True, None)
        )

    def test_an_uncertain_close_is_kept_and_repeated(self):
        for close, kind in ((Mock(side_effect=OSError), OSError), (Mock(), subject.ServeRefusal)):
            owner = self.owner()
            owner._api_acquiring = True
            response = SimpleNamespace(close=close, _closed=1)
            owner._register_api_response(response)
            (record,) = owner._api_responses
            errors = []
            for _ in range(2):
                with self.assertRaises(kind) as caught:
                    response.close()
                errors.append(caught.exception)
            with self.subTest(kind=kind):
                self.assertIs(errors[0], errors[1])
                self.assertIs(record["error"], errors[0])
                self.assertIs(record["closed"], False)
                close.assert_called_once_with()
        self.assertEqual(str(errors[0]), "cleanup")


# ============================
# ============================
# ======= 2/ Readiness =======
# ============================
# ============================


class Readiness(ServeCase):
    def setUp(self):
        super().setUp()
        self.calls = []
        self.during = {"discover": lambda: None, "open_request": lambda: None}

        def helper(name):
            def call(*arguments, **options):
                self.calls.append((name, arguments, options))
                options["pre_acquire"]()
                options["progress"]()
                if name == "discover":
                    response = fixture.FakeResponse(dict(self.ready.operation.listener))
                else:
                    response = fixture.admission_response(self.ready, arguments[7])
                self.assertTrue(options["register"](response))
                self.during[name]()
                if name == "discover":
                    response.close()
                    return dict(response.listener)
                return response

            return call

        for name in ("discover", "open_request"):
            self.install(patch.object(subject.API, name, side_effect=helper(name)))

    def started(self, **options):
        self.ready = self.owner(**options).prepare().start()
        return self.ready

    def test_the_two_helpers_ask_the_canonical_runtime_for_the_alias(self):
        owner = self.started()
        self.assertIs(owner.acquire_readiness(), owner)
        listener, data = owner.operation.listener, owner.session.data
        discover, request = self.calls
        common = (str(self.binary), data["device"], data["inode"], 11434)
        self.assertEqual(discover[:2], ("discover", (*common, 5.0, 60)))
        self.assertEqual(
            request[1][:7], (*common, listener, "GET", "/api/ergopti-native-http-admission")
        )
        self.assertEqual(request[1][8:], ("", ANY, 60))
        for _, _, options in self.calls:
            self.assertEqual(options["source_alias"], owner.alias.proof)
            self.assertEqual(options["absolute_deadline"], NOW + 5)
            self.assertEqual(
                set(options),
                {"source_alias", "register", "absolute_deadline", "progress", "pre_acquire"},
            )

    def test_success_opens_the_api_and_leaves_no_helper(self):
        owner = self.started()
        owner.acquire_readiness()
        self.assertIs(owner._api_ready, True)
        self.assertIs(owner._api_acquiring, False)
        self.assertTrue(owner._api_admission.admitted)
        self.assertEqual([value["closed"] for value in owner._api_responses], [True, True])
        self.assertIsNone(owner._api_current())
        with self.refuses("state"):
            owner.acquire_readiness()
        self.assertTrue(owner.retire(5))
        self.assertIs(owner._api_ready, False)

    def test_any_time_left_admits(self):
        owner = self.started()
        self.clock.now = owner.deadline - 0.5
        owner.acquire_readiness()
        self.assertEqual(self.calls[0][1][4], 0.5)

    def test_the_admission_gets_the_limits_of_the_policy(self):
        owner = self.started()
        admission = Mock(**{"admit.side_effect": lambda _: self.fake_exchange(owner)})
        with patch.object(subject.PULL, "PullOwner", return_value=admission) as build:
            owner.acquire_readiness()
        session, executable, ports, idle, maximum = build.call_args.args
        self.assertEqual(session, owner.session.data)
        self.assertEqual((executable, idle), (str(self.binary), 60))
        self.assertEqual(maximum, owner.policy.shared.maximum_bytes)
        self.assertIsInstance(ports, subject.AUTHORITY.POLICY.BoundAliasPorts)
        admission.admit.assert_called_once_with(5.0)
        self.assertIs(owner._api_admission, admission)

    def fake_exchange(self, owner):
        response = fixture.FakeResponse({})
        owner._register_api_response(response)
        response.close()

    def test_an_admission_that_leaves_no_closed_helper_is_refused(self):
        def leave_open(_):
            self.ready._register_api_response(fixture.FakeResponse({}))

        for admit in (lambda _: None, leave_open):
            owner = self.started()
            with (
                patch.object(subject.PULL, "PullOwner", return_value=Mock(admit=admit)),
                self.refuses("cleanup"),
            ):
                owner.acquire_readiness()
            self.assertFalse(owner._api_ready)
            self.assertIsNone(owner._api_current)
            self.assertFalse(owner._api_acquiring)
            for record in owner._api_responses:
                record["close"]()
            self.assertTrue(owner.retire(5))

    def test_readiness_needs_a_started_and_idle_owner(self):
        for name, value in (
            ("_started", False),
            ("_api_admission", "held"),
            ("_api_ready", True),
            ("_api_acquiring", True),
            ("_retirement_deadline", 0),
        ):
            owner = self.owner()
            owner._started = True
            setattr(owner, name, value)
            with self.subTest(name=name), self.refuses("state"):
                owner.acquire_readiness()
        self.assertEqual(self.calls, [])

    def test_the_listener_event_is_joined_only_when_asked_for(self):
        owner = self.started(listener_event=True)
        self.assertFalse(owner.operation.listener_bound)
        owner.acquire_readiness()
        self.assertTrue(owner.operation.listener_bound)
        self.assertTrue(owner.retire(5))
        owner = self.started()
        owner.acquire_readiness()
        self.assertFalse(owner.operation.listener_bound)

    def test_a_cancellation_before_or_during_the_event_stops_there(self):
        owner = self.started(listener_event=True)
        policy = subject.AUTHORITY.POLICY

        def cancel():
            owner.cancelled = True

        with (
            patch.object(owner.operation, "wait_listener_bound", side_effect=cancel) as joined,
            patch.object(policy, "authenticate", wraps=policy.authenticate) as authenticate,
        ):
            for _ in range(2):
                with self.refuses("cancelled"):
                    owner.acquire_readiness()
        # The second attempt was refused before it waited again
        joined.assert_called_once_with()
        authenticate.assert_not_called()

    def test_the_sealed_authority_must_name_this_listener_and_alias(self):
        for name in ("listener", "source_alias"):
            owner = self.started()
            authenticate = subject.AUTHORITY.POLICY.authenticate

            def foreign(*arguments):
                proof = authenticate(*arguments)
                proof[name] = {**proof[name], "foreign": 1}
                return proof

            with (
                self.subTest(foreign=name),
                patch.object(subject.AUTHORITY.POLICY, "authenticate", side_effect=foreign) as seal,
                self.refuses("session"),
            ):
                owner.acquire_readiness()
            seal.assert_called_once_with(
                owner.authority._written, owner.session._written, owner.policy.shared, os.geteuid()
            )
            self.assertIsNone(owner._api_admission)
            self.assertTrue(owner.retire(5))

    def changes(self, owner):
        """Every fact whose change ends the readiness, as (target, name, value)."""
        operation = owner.operation
        return (
            (owner, "_retirement_deadline", 0),
            (operation, "active", False),
            (operation, "physically_retired", True),
            (operation, "_retirement_started", True),
            (operation, "listener", {**operation.listener, "pid": 1}),
            (owner.session, "_written", b"other"),
            (owner.authority, "_written", b"other"),
        )

    def test_any_changed_identity_closes_the_readiness(self):
        owner = self.started()
        owner.acquire_readiness()
        for target, name, value in self.changes(owner):
            with (
                self.subTest(changed=name),
                patch.object(target, name, value),
                patch.object(owner.session, "validate") as validate,
                self.refuses("state"),
            ):
                owner._api_current()
            validate.assert_not_called()
        owner.cancelled = True
        with (
            patch.object(owner.session, "validate") as validate,
            self.refuses("cancelled"),
        ):
            owner._api_current()
        validate.assert_not_called()

    def test_a_look_validates_both_files_and_the_source_then_looks_again(self):
        owner = self.started()
        owner.acquire_readiness()
        order = []

        def record(name):
            return Mock(side_effect=lambda: order.append(name))

        def stop():
            order.append("source")
            owner.operation.active = False

        with (
            patch.object(owner.session, "validate", record("session")),
            patch.object(owner.authority, "validate", record("authority")),
            patch.object(owner.operation, "recheck_source", stop),
            self.refuses("state"),
        ):
            owner._api_current()
        self.assertEqual(order, ["session", "authority", "source"])

    def test_a_change_during_either_helper_is_refused_after_it(self):
        for name in ("discover", "open_request"):
            owner = self.started()
            self.during[name] = lambda: setattr(owner.operation, "active", False)
            returned = []
            ports = subject.AUTHORITY.POLICY.BoundAliasPorts
            original = getattr(ports, name)

            def observed(self_, *arguments):
                result = original(self_, *arguments)
                returned.append(result)
                return result

            with (
                self.subTest(helper=name),
                patch.object(ports, name, observed),
                self.refuses("state"),
            ):
                owner.acquire_readiness()
            self.assertEqual(returned, [])
            self.during[name] = lambda: None
            owner.retire(5)

    def test_a_change_before_a_helper_never_starts_it(self):
        ports = subject.AUTHORITY.POLICY.BoundAliasPorts
        for name in ("discover", "open_request"):
            owner = self.started()
            original = getattr(ports, name)

            def interrupted(self_, *arguments):
                owner.operation.active = False
                return original(self_, *arguments)

            self.calls.clear()
            with (
                self.subTest(helper=name),
                patch.object(ports, name, interrupted),
                self.refuses("state"),
            ):
                owner.acquire_readiness()
            self.assertNotIn(name, [call[0] for call in self.calls])
            self.assertTrue(owner.retire(5))

    def test_the_admission_starts_and_ends_with_a_look(self):
        # Before the admission exists, before it runs and once it returned
        for look, built, admitted in ((1, 0, 0), (2, 1, 0), (3, 1, 1)):
            owner = self.started()
            looks = []

            def recheck():
                looks.append(1)
                if len(looks) == look:
                    owner.operation.active = False

            admission = Mock(**{"admit.side_effect": lambda _: self.fake_exchange(owner)})
            with (
                self.subTest(look=look),
                patch.object(owner.operation, "recheck_source", recheck),
                patch.object(subject.PULL, "PullOwner", return_value=admission) as build,
                self.refuses("state"),
            ):
                owner.acquire_readiness()
            self.assertEqual((build.call_count, admission.admit.call_count), (built, admitted))
            self.assertFalse(owner._api_ready)
            self.assertTrue(owner.retire(5))

    def test_no_time_left_is_a_deadline_and_not_an_admission(self):
        owner = self.started()
        admission = Mock()

        def monotonic():
            # The last look passes, then the clock reaches the deadline exactly
            reader = sys._getframe(1).f_code.co_name
            return owner.deadline if reader == "acquire_readiness" else NOW

        with (
            patch.object(self.clock, "monotonic", monotonic),
            patch.object(owner.operation, "recheck_source"),
            patch.object(subject.PULL, "PullOwner", return_value=admission),
            self.refuses("deadline"),
        ):
            owner.acquire_readiness()
        admission.admit.assert_not_called()
        self.assertFalse(owner._api_acquiring)


if __name__ == "__main__":
    unittest.main()
