#!/usr/bin/env python3
"""Mesure de latence HTTP (p50/p95/p99) contre l'API deployee.

Deux modes :
  - health  (defaut) : GET /healthz — mesure edge -> ALB -> pod.
  - transfer         : POST /api/v1/transfers — mesure le chemin DSQL + OCC.
                       Necessite deux comptes existants.

Usage:
    python scripts/load-test.py --url https://api.example.com
    python scripts/load-test.py --url https://api.example.com --path /api/v1/info
    python scripts/load-test.py --url https://api.example.com --mode transfer \
        --from-account UUID --to-account UUID --requests 300 --concurrency 16

Les connexions ne sont pas reutilisees : la latence inclut TCP + TLS, comme
un client sans keep-alive. Pour une mesure applicative pure, utiliser un client
avec pool de connexions.
"""

from __future__ import annotations

import argparse
import json
import statistics
import sys
import time
import urllib.error
import urllib.request
import uuid
from concurrent.futures import ThreadPoolExecutor, as_completed
from dataclasses import dataclass


@dataclass
class Result:
    latency_ms: float
    status: int
    region: str
    error: str | None = None


def one_request(url: str, method: str, body: dict | None, idempotency_key: str | None,
                timeout: float) -> Result:
    data = None
    headers = {"Accept": "application/json", "Connection": "close"}
    if body is not None:
        data = json.dumps(body).encode()
        headers["Content-Type"] = "application/json"
    if idempotency_key:
        headers["Idempotency-Key"] = idempotency_key

    req = urllib.request.Request(url, data=data, headers=headers, method=method)
    start = time.perf_counter()
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            resp.read()
            elapsed = (time.perf_counter() - start) * 1000
            return Result(elapsed, resp.status, resp.headers.get("X-Region", "?"))
    except urllib.error.HTTPError as exc:
        exc.read()
        elapsed = (time.perf_counter() - start) * 1000
        return Result(elapsed, exc.code, exc.headers.get("X-Region", "?"),
                      f"HTTP {exc.code}")
    except Exception as exc:  # noqa: BLE001 - CLI
        elapsed = (time.perf_counter() - start) * 1000
        return Result(elapsed, 0, "?", str(exc))


def percentile(values: list[float], pct: float) -> float:
    if not values:
        return 0.0
    ordered = sorted(values)
    index = min(len(ordered) - 1, max(0, int(round((pct / 100.0) * (len(ordered) - 1)))))
    return ordered[index]


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--url", required=True, help="URL de base de l'API")
    parser.add_argument("--path", default="/healthz")
    parser.add_argument("--mode", choices=["health", "transfer"], default="health")
    parser.add_argument("--from-account")
    parser.add_argument("--to-account")
    parser.add_argument("--amount-cents", type=int, default=1)
    parser.add_argument("--requests", type=int, default=500)
    parser.add_argument("--concurrency", type=int, default=32)
    parser.add_argument("--warmup", type=int, default=20)
    parser.add_argument("--timeout", type=float, default=10.0)
    args = parser.parse_args()

    base = args.url.rstrip("/")
    if args.mode == "transfer" and (not args.from_account or not args.to_account):
        parser.error("--from-account et --to-account sont requis en mode transfer")

    def make_request() -> Result:
        if args.mode == "transfer":
            return one_request(
                f"{base}/api/v1/transfers", "POST",
                {
                    "from_account": args.from_account,
                    "to_account": args.to_account,
                    "amount_cents": args.amount_cents,
                },
                str(uuid.uuid4()), args.timeout,
            )
        return one_request(f"{base}{args.path}", "GET", None, None, args.timeout)

    print(f"URL       : {base}{args.path if args.mode == 'health' else '/api/v1/transfers'}")
    print(f"Mode      : {args.mode}")
    print(f"Requetes  : {args.requests} (concurrence {args.concurrency}, warmup {args.warmup})\n")

    for _ in range(args.warmup):
        make_request()

    started = time.perf_counter()
    results: list[Result] = []
    with ThreadPoolExecutor(max_workers=args.concurrency) as pool:
        futures = [pool.submit(make_request) for _ in range(args.requests)]
        for future in as_completed(futures):
            results.append(future.result())
    duration = time.perf_counter() - started

    ok = [r for r in results if 200 <= r.status < 300]
    failures = [r for r in results if not (200 <= r.status < 300)]
    latencies = [r.latency_ms for r in ok]
    regions: dict[str, int] = {}
    for r in results:
        regions[r.region] = regions.get(r.region, 0) + 1

    if not latencies:
        print("Aucune requete reussie.", file=sys.stderr)
        for r in failures[:5]:
            print(f"  {r.status} {r.error}", file=sys.stderr)
        return 1

    summary = {
        "requests_ok": len(ok),
        "requests_failed": len(failures),
        "error_rate_pct": round(len(failures) * 100.0 / len(results), 2),
        "rps": round(len(results) / duration, 2),
        "latency_ms": {
            "min": round(min(latencies), 2),
            "p50": round(percentile(latencies, 50), 2),
            "p95": round(percentile(latencies, 95), 2),
            "p99": round(percentile(latencies, 99), 2),
            "max": round(max(latencies), 2),
            "mean": round(statistics.mean(latencies), 2),
        },
        "regions": regions,
    }
    print(json.dumps(summary, indent=2, ensure_ascii=False))

    p99 = summary["latency_ms"]["p99"]
    print(f"\np99 = {p99} ms")
    if args.mode == "health":
        print("Note : ce mode mesure le chemin edge/ALB/pod, sans DSQL.")
    else:
        print("Note : inclut le commit DSQL et les retries OCC eventuels.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
