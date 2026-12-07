#!/usr/bin/env python3
"""Show whether a redirect chain preserves the request identity.

Some downloaders re-issue the redirected request with a fresh, "clean" HTTP
client. Sites that serve different content by client then answer the final hop
with HTML, a bot check, or a 403 instead of the file — which is what makes
otherwise-valid links (video sites, link shorteners, debrid hosts) look broken.

This probe follows the same chain twice:

  A. forwarding the caller's identity (User-Agent, Accept, custom headers) on
     every hop,
  B. resetting it on the hop after the redirect, the way a buggy client does.

It then prints the identity the final endpoint actually received, so the
difference is visible in one screen.

Default target is a public httpbin chain, so no private links are needed:

    python3 mdm_redirect_probe.py

Point it at a real chain with:

    python3 mdm_redirect_probe.py --url "https://example.com/go/123"

By tres9lo — https://github.com/tres9lo
License: MIT
"""

from __future__ import annotations

import argparse
import json
import sys
import urllib.error
import urllib.parse
import urllib.request

DEFAULT_TARGET = (
    "https://httpbin.org/redirect-to?status_code=302&url="
    + urllib.parse.quote("https://httpbin.org/headers", safe="")
)
DEFAULT_UA = (
    "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 "
    "(KHTML, like Gecko) Chrome/131.0 Safari/537.36"
)
MAX_HOPS = 10


class NoRedirect(urllib.request.HTTPRedirectHandler):
    """Stop at the first redirect so we can inspect each hop ourselves."""

    def redirect_request(self, req, fp, code, msg, headers, newurl):  # noqa: D102
        return None


def fetch(url: str, headers: dict[str, str], timeout: float):
    """GET url without following redirects. Returns (status, headers, body)."""
    opener = urllib.request.build_opener(NoRedirect)
    request = urllib.request.Request(url, headers=headers)
    try:
        with opener.open(request, timeout=timeout) as response:
            return response.status, dict(response.headers), response.read()
    except urllib.error.HTTPError as exc:
        # A blocked redirect surfaces as an HTTPError carrying the Location.
        return exc.code, dict(exc.headers), exc.read()


def walk(url: str, headers: dict[str, str], reset_on_redirect: bool, timeout: float):
    """Follow the chain, optionally dropping the identity after hop 1."""
    chain = []
    current = url
    current_headers = dict(headers)

    for hop in range(MAX_HOPS):
        if hop > 0 and reset_on_redirect:
            # The bug: the redirect target is fetched by a fresh client.
            current_headers = {}

        status, resp_headers, body = fetch(current, current_headers, timeout)
        chain.append((current, status))

        location = resp_headers.get("Location") or resp_headers.get("location")
        if status in (301, 302, 303, 307, 308) and location:
            current = urllib.parse.urljoin(current, location)
            continue
        return chain, status, resp_headers, body

    return chain, status, resp_headers, body


def identity_seen(body: bytes) -> dict[str, str | None]:
    """Pull the identity the final endpoint echoed back (httpbin /headers)."""
    try:
        payload = json.loads(body.decode("utf-8", "replace"))
    except (ValueError, UnicodeDecodeError):
        return {"error": "final response was not JSON — got: " + body[:80].decode("utf-8", "replace")}

    echoed = payload.get("headers", payload) if isinstance(payload, dict) else {}
    lowered = {str(k).lower(): v for k, v in echoed.items()}
    return {
        "User-Agent": lowered.get("user-agent"),
        "X-Probe": lowered.get("x-probe"),
        "Accept": lowered.get("accept"),
    }


def run(label: str, url: str, headers: dict[str, str], reset: bool, timeout: float):
    print(f"--- {label} ---")
    chain, status, _, body = walk(url, headers, reset, timeout)
    for index, (hop_url, hop_status) in enumerate(chain, start=1):
        print(f"  hop {index}: [{hop_status}] {hop_url}")
    print(f"  final status: {status}")

    seen = identity_seen(body)
    if "error" in seen:
        print(f"  {seen['error']}")
        print("  (the chain did not end on a header-echo endpoint)")
        return None

    for key, value in seen.items():
        print(f"  final request sent {key}: {value!r}")
    return seen


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Check whether a redirect chain keeps the request identity."
    )
    parser.add_argument(
        "--url",
        default=DEFAULT_TARGET,
        help="redirecting URL to probe (default: a public httpbin chain)",
    )
    parser.add_argument("--ua", default=DEFAULT_UA, help="User-Agent to send")
    parser.add_argument("--timeout", type=float, default=15.0, help="per-request timeout, seconds")
    args = parser.parse_args()

    headers = {
        "User-Agent": args.ua,
        "Accept": "*/*",
        "X-Probe": "free-tv-redirect-probe",
    }

    print(f"Probing: {args.url}")
    print(f"Sending User-Agent: {args.ua!r}\n")

    try:
        preserved = run("A. identity preserved on every hop", args.url, headers, False, args.timeout)
        print()
        reset = run("B. identity reset after the redirect (the bug)", args.url, headers, True, args.timeout)
    except urllib.error.URLError as exc:
        print(f"network error: {exc}", file=sys.stderr)
        print("Check your connection, or pass a --url you can reach.", file=sys.stderr)
        return 2

    if not preserved or not reset:
        return 1

    same_ua = preserved["User-Agent"] == reset["User-Agent"]
    same_probe = preserved["X-Probe"] == reset["X-Probe"]

    print()
    print("=== result ===")
    print(f"  identity survived the chain when forwarded : {preserved['User-Agent'] is not None}")
    print(f"  identity survived the chain when reset     : {reset['User-Agent'] is not None}")
    print(f"  the two final requests looked identical    : {same_ua and same_probe}")

    if not same_ua or not same_probe:
        print()
        print("  A server that varies on User-Agent (video sites, bot checks) can")
        print("  serve a different body to case B. If MDM's downloads look like case")
        print("  B, the redirect is being followed by a fresh client instead of")
        print("  continuing the original request context.")
        return 0

    print()
    print("  The chain preserved identity in both cases; this endpoint does not")
    print("  vary on headers, so it cannot show the bug.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
