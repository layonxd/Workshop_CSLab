import json
import os
import shutil
import subprocess
import tempfile

# Pasta de cache partilhada para não descarregar os providers AWS/random em cada ficheiro
CACHE_DIR = os.path.abspath("./.tf_cache")


def validate_tf(tf_path, output_dir):
    os.makedirs(CACHE_DIR, exist_ok=True)
    os.makedirs(output_dir, exist_ok=True)

    env = {
        **os.environ,
        "TF_PLUGIN_CACHE_DIR": CACHE_DIR,
        "TF_IN_AUTOMATION": "1",
    }

    filename = os.path.basename(tf_path)
    report_path = os.path.join(output_dir, filename[:-3] + ".json")

    result = {
        "file": filename,
        "valid": False,
        "stage": "init",
        "errors": [],
    }

    with tempfile.TemporaryDirectory() as tmp:
        shutil.copy2(tf_path, os.path.join(tmp, "main.tf"))

        # 1. Inicializar providers offline (usa a cache após o 1.º ficheiro)
        init_proc = subprocess.run(
            ["terraform", "init", "-backend=false", "-input=false", "-no-color"],
            cwd=tmp,
            env=env,
            capture_output=True,
            text=True,
        )

        if init_proc.returncode != 0:
            result["errors"].append(init_proc.stderr.strip())
            with open(report_path, "w", encoding="utf-8") as f:
                json.dump(result, f, indent=2)
            return False, result["errors"]

        # 2. Validar sintaxe HCL e argumentos dos recursos AWS
        result["stage"] = "validate"
        val_proc = subprocess.run(
            ["terraform", "validate", "-json"],
            cwd=tmp,
            env=env,
            capture_output=True,
            text=True,
        )

        try:
            val_json = json.loads(val_proc.stdout)
            is_valid = val_json.get("valid", False)
            result["valid"] = is_valid

            for diag in val_json.get("diagnostics", []):
                if diag.get("severity") == "error":
                    summary = diag.get("summary", "")
                    detail = diag.get("detail", "")
                    result["errors"].append(f"{summary}: {detail}".strip(": "))
        except json.JSONDecodeError:
            result["errors"].append(val_proc.stderr.strip())

    with open(report_path, "w", encoding="utf-8") as f:
        json.dump(result, f, indent=2)

    return result["valid"], result["errors"]