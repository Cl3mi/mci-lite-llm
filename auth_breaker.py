"""Circuit breaker for credential failures.

The uni API permanently bans an IP after repeated authentication failures, so after LIMIT consecutive 401/403
answers the proxy stops calling the uni API for COOLDOWN seconds and fails fast instead. After the cooldown one
trial request is let through: if it fails again the breaker re-opens at once, if it succeeds it closes.
State is in memory: `docker compose restart` (e.g. after fixing .env) resets it.

  AUTH_FAILURE_LIMIT      consecutive 401/403 before pausing (default 3, 0 disables the breaker)
  AUTH_COOLDOWN_SECONDS   pause length (default 600)
"""

import os
import threading
import time

AUTH_STATUSES = (401, 403)


class AuthBreaker:
    def __init__(self, limit=3, cooldown=600.0, clock=time.monotonic):
        self.limit, self.cooldown, self.clock = limit, cooldown, clock
        self.failures = 0
        self.opened_at = None
        self._lock = threading.Lock()

    def check(self):
        """None if a call may go to the uni API, else the message to fail fast with."""
        if not self.limit:
            return None
        with self._lock:
            if self.opened_at is None:
                return None
            left = self.cooldown - (self.clock() - self.opened_at)
            if left <= 0:  # half-open: one trial call; a single further failure re-opens
                self.opened_at = None
                self.failures = self.limit - 1
                return None
            return (f"Calls to the uni API are paused for another {int(left)} s: it rejected the credentials "
                    f"{self.limit} times in a row and repeated failures get the IP banned. Fix UNI_API_KEY / "
                    f"UNI_CLIENT_ID in .env, then run `docker compose restart`.")

    def record(self, status: int) -> None:
        if not self.limit:
            return
        with self._lock:
            if status in AUTH_STATUSES:
                self.failures += 1
                if self.failures >= self.limit:
                    self.opened_at = self.clock()
            elif status < 400:
                self.failures = 0
                self.opened_at = None


breaker = AuthBreaker(limit=int(os.environ.get("AUTH_FAILURE_LIMIT") or 3),
                      cooldown=float(os.environ.get("AUTH_COOLDOWN_SECONDS") or 600))
