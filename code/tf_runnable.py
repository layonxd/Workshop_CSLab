"""
Checks every *_code.tf in a folder with `terraform init` + `terraform validate`.
Files that fail are backed up and their contents replaced with a "FAILED RUN" comment.

In main.py:
    import tf_runnable as tfr
    results = tfr.validate_and_replace(di)     # di = "Returns"
"""
import os
import shutil
import subprocess
import tempfile
import json

PLUGIN_CACHE = os.path.abspath("tf_plugin_cache")  # providers are downloaded once and reused

_PREFLIGHT_TF = 'terraform {\n  required_providers {\n    aws = { source = "hashicorp/aws" }\n  }\n}\n'


def _run(cmd, cwd, timeout=300):
    env = {**os.environ, "TF_PLUGIN_CACHE_DIR": PLUGIN_CACHE, "TF_IN_AUTOMATION": "1"}
    return subprocess.run(cmd, cwd=cwd, capture_output=True, text=True, timeout=timeout, env=env)


def _preflight():
    """Make sure terraform + provider download work, so a network problem
    doesn't get every file marked as failed."""
    with tempfile.TemporaryDirectory() as tmp:
        with open(os.path.join(tmp, "main.tf"), "w", encoding="utf-8") as f:
            f.write(_PREFLIGHT_TF)
        r = _run(["terraform", "init", "-backend=false", "-input=false", "-no-color"], tmp)
        if r.returncode != 0:
            raise RuntimeError("terraform init failed on a known-good config "
                               "(no internet?). Nothing was changed.\n" + r.stderr.strip())


def _check(path):
    """Return (ok, message) for a single .tf file."""
    with tempfile.TemporaryDirectory() as tmp:
        shutil.copy(path, os.path.join(tmp, "main.tf"))
        try:
            init = _run(["terraform", "init", "-backend=false", "-input=false", "-no-color"], tmp)
            if init.returncode != 0:
                return False, "init: " + init.stderr.strip()
            val = _run(["terraform", "validate", "-no-color"], tmp)
            if val.returncode != 0:
                return False, "validate: " + (val.stderr.strip() or val.stdout.strip())
        except subprocess.TimeoutExpired:
            return False, "timeout"
    return True, ""



def validate_and_replace(directory="Returns", suffix="_code.tf", log_dir="Validation_Reports"):
    """
    Validate every file in `directory`. Files are NEVER modified.
    Writes a JSON log {filename: {"ok": bool, "message": str}} and returns the same dict.
    """
    if not shutil.which("terraform"):
        raise RuntimeError("terraform not found on PATH (check: terraform -version)")
    os.makedirs(PLUGIN_CACHE, exist_ok=True)
    _preflight()
    os.makedirs(log_dir, exist_ok=True)

    results = {}
    for name in sorted(os.listdir(directory)):
        if not name.endswith(suffix):
            continue
        ok, msg = _check(os.path.join(directory, name))
        results[name] = {"ok": ok, "message": msg}
        print(f"{'PASS' if ok else 'FAIL'}  {name}")

    with open(os.path.join(log_dir, "validation_results.json"), "w", encoding="utf-8") as f:
        json.dump(results, f, indent=2)

    passed = sum(1 for r in results.values() if r["ok"])
    print(f"{passed}/{len(results)} files passed terraform validate")
    return results