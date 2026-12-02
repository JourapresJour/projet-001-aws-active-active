#!/usr/bin/env python3
"""Test fonctionnel de bout en bout de l'API ledger.

Usage:
    python scripts/smoke-test.py --url https://api.example.com
    python scripts/smoke-test.py            # lit `terraform output -raw api_url`
"""

from __future__ import annotations

import argparse
import json
import subprocess
import sys
import time
import urllib.error
import urllib.request
import uuid
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def terraform_api_url() -> str:
    result = subprocess.run(
        ["terraform", "-chdir=terraform", "output", "-raw", "api_url"],
        cwd=ROOT,
        check=True,
        capture_output=True,
        text=True,
    )
    return result.stdout.strip()


def call(method: str, url: str, body: dict | None = None,
         headers: dict | None = None, timeout: float = 10.0) -> tuple[int, dict, dict]:
    data = None
    hdrs = {"Accept": "application/json"}
    if body is not None:
        data = json.dumps(body).encode()
        hdrs["Content-Type"] = "application/json"
    if headers:
        hdrs.update(headers)

    req = urllib.request.Request(url, data=data, headers=hdrs, method=method)
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            payload = resp.read()
            parsed = json.loads(payload) if payload else {}
            return resp.status, dict(resp.headers), parsed
    except urllib.error.HTTPError as exc:
        payload = exc.read()
        try:
            parsed = json.loads(payload) if payload else {}
        except json.JSONDecodeError:
            parsed = {"raw": payload.decode(errors="replace")}
        return exc.code, dict(exc.headers), parsed


def expect(condition: bool, message: str) -> None:
    if not condition:
        raise AssertionError(message)
    print(f"  ok  {message}")


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--url", help="URL de base (defaut : sortie Terraform api_url)")
    parser.add_argument("--timeout", type=float, default=10.0)
    args = parser.parse_args()

    base = (args.url or terraform_api_url()).rstrip("/")
    print(f"Base URL : {base}\n")

    # Attente de readiness (le DNS/ALB peut mettre quelques minutes).
    deadline = time.time() + 90
    while True:
        try:
            status, headers, _ = call("GET", f"{base}/readyz", timeout=args.timeout)
            if status == 200:
                break
        except (urllib.error.URLError, TimeoutError):
            pass
        if time.time() > deadline:
            print("readyz toujours indisponible apres 90 s", file=sys.stderr)
            return 1
        time.sleep(5)

    regions: set[str] = set()

    print("1. Sante et identite")
    status, headers, body = call("GET", f"{base}/healthz", timeout=args.timeout)
    expect(status == 200, "GET /healthz -> 200")
    region = headers.get("X-Region", "?")
    regions.add(region)
    expect(body.get("status") == "ok", f"healthz status=ok (region {region})")

    status, headers, info = call("GET", f"{base}/api/v1/info", timeout=args.timeout)
    expect(status == 200, "GET /api/v1/info -> 200")
    regions.add(headers.get("X-Region", "?"))

    print("\n2. Comptes")
    status, headers, alice = call(
        "POST", f"{base}/api/v1/accounts",
        {"owner": "alice", "initial_balance_cents": 100_000}, timeout=args.timeout,
    )
    expect(status == 201, "creation compte alice -> 201")
    expect(alice["balance_cents"] == 100_000, "solde initial alice = 100000")
    alice_id = alice["id"]
    regions.add(headers.get("X-Region", "?"))

    status, _, bob = call(
        "POST", f"{base}/api/v1/accounts",
        {"owner": "bob", "initial_balance_cents": 50_000}, timeout=args.timeout,
    )
    expect(status == 201, "creation compte bob -> 201")
    bob_id = bob["id"]

    print("\n3. Transfert ACID + idempotence")
    idem = str(uuid.uuid4())
    transfer_body = {
        "from_account": alice_id,
        "to_account": bob_id,
        "amount_cents": 2_500,
    }
    status, headers, first = call(
        "POST", f"{base}/api/v1/transfers", transfer_body,
        {"Idempotency-Key": idem}, timeout=args.timeout,
    )
    expect(status == 201, "transfert -> 201")
    expect(first["idempotent_replay"] is False, "premier appel non rejoue")
    transfer_id = first["transfer"]["id"]
    regions.add(headers.get("X-Region", "?"))

    status, _, replay = call(
        "POST", f"{base}/api/v1/transfers", transfer_body,
        {"Idempotency-Key": idem}, timeout=args.timeout,
    )
    expect(status == 200, "rejeu idempotent -> 200")
    expect(replay["idempotent_replay"] is True, "rejeu signale comme tel")
    expect(replay["transfer"]["id"] == transfer_id, "meme transfert retourne")

    status, _, stored = call(
        "GET", f"{base}/api/v1/transfers/{idem}", timeout=args.timeout,
    )
    expect(status == 200 and stored["id"] == transfer_id, "GET transfert par cle d'idempotence")

    status, _, alice_after = call(
        "GET", f"{base}/api/v1/accounts/{alice_id}", timeout=args.timeout,
    )
    status_b, _, bob_after = call(
        "GET", f"{base}/api/v1/accounts/{bob_id}", timeout=args.timeout,
    )
    expect(status == 200 and status_b == 200, "lecture des deux soldes")
    expect(alice_after["balance_cents"] == 97_500, "solde alice = 97500")
    expect(bob_after["balance_cents"] == 52_500, "solde bob = 52500")

    print("\n4. Transfert refuse pour solde insuffisant")
    status, _, refused = call(
        "POST", f"{base}/api/v1/transfers",
        {"from_account": alice_id, "to_account": bob_id, "amount_cents": 10_000_000},
        {"Idempotency-Key": str(uuid.uuid4())}, timeout=args.timeout,
    )
    expect(status == 409, "solde insuffisant -> 409")

    print("\n5. Sessions : DSQL + cache ElastiCache")
    status, headers, created = call(
        "POST", f"{base}/api/v1/sessions", {"subject": "user-42"}, timeout=args.timeout,
    )
    expect(status == 201, "creation session -> 201")
    session_id = created["session"]["id"]
    regions.add(headers.get("X-Region", "?"))

    status, _, first_read = call(
        "GET", f"{base}/api/v1/sessions/{session_id}", timeout=args.timeout,
    )
    expect(status == 200, "premiere lecture session -> 200")
    status, _, second_read = call(
        "GET", f"{base}/api/v1/sessions/{session_id}", timeout=args.timeout,
    )
    expect(status == 200 and second_read["session"]["id"] == session_id,
           "seconde lecture session -> 200")
    expect(second_read["source"] == "redis",
           f"seconde lecture servie par Redis (source={second_read['source']})")

    print(f"\nRegions vues via X-Region : {', '.join(sorted(regions))}")
    print("\nSMOKE TEST : SUCCES")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except AssertionError as exc:
        print(f"\nSMOKE TEST : ECHEC - {exc}", file=sys.stderr)
        sys.exit(1)
    except Exception as exc:  # noqa: BLE001 - CLI
        print(f"\nSMOKE TEST : ERREUR - {exc}", file=sys.stderr)
        sys.exit(2)
