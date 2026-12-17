"""Runs inside the pinned LiteLLM image (see run-tests.sh). Pure logic, injected clock."""

import os
import sys
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))

from auth_breaker import AuthBreaker  # noqa: E402


class Clock:
    def __init__(self):
        self.now = 0.0

    def __call__(self):
        return self.now


class BreakerTest(unittest.TestCase):
    def setUp(self):
        self.clock = Clock()
        self.b = AuthBreaker(limit=3, cooldown=600, clock=self.clock)

    def fail(self, n, status=403):
        for _ in range(n):
            self.b.record(status)

    def test_closed_until_limit(self):
        self.fail(2)
        self.assertIsNone(self.b.check())

    def test_opens_after_limit_consecutive_auth_failures(self):
        self.fail(3)
        self.assertIn("paused", self.b.check())

    def test_401_counts_too(self):
        self.fail(3, status=401)
        self.assertIsNotNone(self.b.check())

    def test_success_resets_the_count(self):
        self.fail(2)
        self.b.record(200)
        self.fail(2)
        self.assertIsNone(self.b.check())

    def test_other_errors_do_not_count_or_reset(self):
        self.fail(2)
        self.b.record(500)
        self.b.record(404)
        self.assertEqual(self.b.failures, 2)
        self.b.record(403)
        self.assertIsNotNone(self.b.check())

    def test_cooldown_then_one_trial_then_reopen_on_failure(self):
        self.fail(3)
        self.clock.now = 599
        self.assertIsNotNone(self.b.check())
        self.clock.now = 601
        self.assertIsNone(self.b.check())      # trial call allowed
        self.b.record(403)                      # trial fails
        self.assertIsNotNone(self.b.check())    # open again immediately

    def test_trial_success_closes(self):
        self.fail(3)
        self.clock.now = 601
        self.assertIsNone(self.b.check())
        self.b.record(200)
        self.fail(2)
        self.assertIsNone(self.b.check())

    def test_limit_zero_disables(self):
        b = AuthBreaker(limit=0)
        for _ in range(10):
            b.record(403)
        self.assertIsNone(b.check())


if __name__ == "__main__":
    unittest.main()
