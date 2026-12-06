#!/usr/bin/env python3
import hashlib
import json
import os
import sys

here = os.path.dirname(os.path.abspath(__file__))


def sha256_file(name):
    with open(os.path.join(here, name), "rb") as f:
        return hashlib.sha256(f.read()).hexdigest()


def main():
    try:
        sys.stdout.reconfigure(encoding="utf-8")
    except (AttributeError, ValueError):
        pass
    errors = 0
    with open(os.path.join(here, "manifiesto.json"), encoding="utf-8") as f:
        manifest = json.load(f)

    print("Ficheros del manifiesto:")
    for name, expected in sorted(manifest["files"].items()):
        ok = sha256_file(name) == expected
        errors += 0 if ok else 1
        print(f"  {'OK   ' if ok else 'FALLO'} {name}")

    chains = {}
    with open(os.path.join(here, "evidencias.jsonl"), encoding="utf-8") as f:
        for line in f:
            if line.strip():
                row = json.loads(line)
                chains.setdefault(row["target_id"], []).append(row)

    print("\nCadenas de comprobaciones:")
    for target_id, rows in chains.items():
        broken = 0
        previous = None
        for row in rows:
            payload = "|".join([row["prev_hash"], row["at"], row["status"], row["data"]])
            if hashlib.sha256(payload.encode("utf-8")).hexdigest() != row["hash"]:
                broken += 1
            if previous is not None and row["prev_hash"] != previous:
                broken += 1
            previous = row["hash"]
        errors += broken
        label = "conexión" if target_id is None else f"objetivo {target_id}"
        print(f"  {'OK   ' if broken == 0 else 'FALLO'} {label}: {len(rows)} comprobaciones")

    tsr = os.path.join(here, "manifiesto.tsr")
    if os.path.exists(tsr):
        print("\nSello de tiempo: compruébalo con OpenSSL (ver LEEME.txt).")
    print("\nResultado:", "íntegro" if errors == 0 else f"{errors} errores")
    return 0 if errors == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
