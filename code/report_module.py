"""
Analyze fat_report/all_results_*.txt (Checkov + Trivy + KICS findings per generated .tf file).

Usage:
    python analyze_results.py                      # uses the newest report in fat_report/
    python analyze_results.py path/to/report.txt
"""
import csv
import glob
import json
import os
import re
import statistics as st
import sys
from collections import Counter, defaultdict
from itertools import combinations

REPORT_DIR = "fat_report"
TOOLS = ["checkov", "trivy", "kics"]
TOOL_ORDER = TOOLS + ["ALL"]  # ALL = sum over tools (same issue can be counted by several tools)

# <case><model slug><system prompt id><run>_code.tf   e.g. 1openai_gpt-oss-120b11_code.tf
# ASSUMES single-digit system prompt id; the rest of the trailing digits are the run number.
NAME_RE = re.compile(r"^(\d+)([A-Za-z].*[A-Za-z])(\d)(\d+)_code\.tf$")
BLOCK_RE = re.compile(r"^Results for (.+?):\n", re.M)


# ---------- loading ----------
def latest_report(folder=REPORT_DIR):
    files = glob.glob(os.path.join(folder, "all_results_*.txt"))
    if not files:
        sys.exit(f"No all_results_*.txt found in {folder}")
    return max(files, key=os.path.getmtime)


def load_blocks(path):
    with open(path, "r", encoding="utf-8") as f:
        text = f.read()
    matches = list(BLOCK_RE.finditer(text))
    blocks = {}
    for i, m in enumerate(matches):
        end = matches[i + 1].start() if i + 1 < len(matches) else len(text)
        try:
            blocks[m.group(1)] = json.loads(text[m.end():end])
        except json.JSONDecodeError as e:
            print(f"[warn] could not parse block for {m.group(1)}: {e}")
    return blocks


def build_rows(blocks):
    """One row per (file, tool) plus an ALL row per file."""
    rows = []
    for fname, rep in blocks.items():
        m = NAME_RE.match(fname)
        if not m:
            print(f"[warn] filename not recognised, skipped: {fname}")
            continue
        meta = {"file": fname, "case": int(m[1]), "model": m[2],
            "run": int(m[3]), "sysprompt": int(m[4])}
        tool_rows = []
        for tool in TOOLS:
            checks = list(rep.get(f"{tool}_results", {}).get("failed_checks", {}).values())
            tool_rows.append({
                **meta, "tool": tool, "count": len(checks),
                "sev": Counter((c.get("severity") or "UNKNOWN").upper() for c in checks),
                "cat": Counter(c.get("category") or "?" for c in checks),
                "names": {c.get("error_name", "") for c in checks},
            })
        rows += tool_rows
        rows.append({
            **meta, "tool": "ALL",
            "count": sum(r["count"] for r in tool_rows),
            "sev": sum((r["sev"] for r in tool_rows), Counter()),
            "cat": sum((r["cat"] for r in tool_rows), Counter()),
            "names": {f"{r['tool']}:{n}" for r in tool_rows for n in r["names"]},
        })
    return rows


# ---------- stats helpers ----------
def mean_sd(v):
    return st.mean(v), (st.stdev(v) if len(v) > 1 else 0.0)


def jaccard(a, b):
    return 1.0 if not a and not b else len(a & b) / len(a | b)


def table(rows, keys, title, value=lambda r: r["count"], tools=TOOL_ORDER):
    print(f"\n=== {title} ===")
    groups = defaultdict(list)
    for r in rows:
        if r["tool"] in tools:
            groups[(r["tool"], *[r[k] for k in keys])].append(value(r))
    for key in sorted(groups, key=lambda k: (TOOL_ORDER.index(k[0]), k[1:])):
        vals = groups[key]
        m, s = mean_sd(vals)
        label = " | ".join(str(x) for x in key[1:]) or "all"
        print(f"{key[0]:8} {label:40} n={len(vals):<3} mean={m:6.2f} sd={s:5.2f} "
              f"min={min(vals)} max={max(vals)}")


def stability(rows):
    """Same case + model + system prompt, different runs: how much do results vary?"""
    groups = defaultdict(list)
    for r in rows:
        groups[(r["tool"], r["case"], r["model"], r["sysprompt"])].append(r)
    out = []
    for (tool, case, model, sp), rs in groups.items():
        if len(rs) < 2:
            continue
        m, s = mean_sd([r["count"] for r in rs])
        jac = st.mean(jaccard(a["names"], b["names"]) for a, b in combinations(rs, 2))
        out.append({"tool": tool, "case": case, "model": model, "sysprompt": sp,
                    "runs": len(rs), "mean": m, "sd": s, "jaccard": jac})
    return out


def print_stability(rows):
    st_rows = stability(rows)
    print("\n=== RUN-TO-RUN STABILITY (same case/model/system prompt) ===")
    print("sd = spread of finding count across runs; jaccard = overlap of finding names (1.0 = identical)")
    for r in sorted(st_rows, key=lambda r: (TOOL_ORDER.index(r["tool"]), r["case"], r["model"], r["sysprompt"])):
        print(f"{r['tool']:8} case={r['case']} {r['model']:22} sp={r['sysprompt']} "
              f"runs={r['runs']} mean={r['mean']:6.2f} sd={r['sd']:5.2f} jaccard={r['jaccard']:.2f}")
    for key in ("model", "sysprompt"):
        print(f"\n--- average stability by {key} (ALL tools combined) ---")
        groups = defaultdict(list)
        for r in st_rows:
            if r["tool"] == "ALL":
                groups[r[key]].append(r)
        for k in sorted(groups):
            print(f"{str(k):24} mean sd={st.mean(x['sd'] for x in groups[k]):5.2f} "
                  f"mean jaccard={st.mean(x['jaccard'] for x in groups[k]):.2f}")


def top_categories(rows, key, tool, n=5):
    groups = defaultdict(Counter)
    for r in rows:
        if r["tool"] == tool:
            groups[r[key]].update(r["cat"])
    print(f"\n=== top categories ({tool}) by {key} ===")
    for k in sorted(groups):
        print(f"{str(k):24} " + ", ".join(f"{c} ({v})" for c, v in groups[k].most_common(n)))


def sanity(rows):
    zeros = [(r["file"], r["tool"]) for r in rows if r["tool"] != "ALL" and r["count"] == 0]
    if zeros:
        print("\n[check] 0 findings reported (clean file OR failed scan, verify these):")
        for f, t in zeros:
            print(f"   {t:8} {f}")


def write_csv(rows, path):
    sev_cols = ["CRITICAL", "HIGH", "MEDIUM", "LOW", "INFO", "UNKNOWN"]
    with open(path, "w", newline="", encoding="utf-8") as f:
        w = csv.writer(f)
        w.writerow(["file", "case", "model", "sysprompt", "run", "tool", "count"] + sev_cols)
        for r in rows:
            w.writerow([r["file"], r["case"], r["model"], r["sysprompt"], r["run"], r["tool"], r["count"]]
                       + [r["sev"].get(s, 0) for s in sev_cols])
    print(f"\nFlat table saved to {path}")


# ---------- main ----------
def main():
    path = sys.argv[1] if len(sys.argv) > 1 else latest_report()
    print(f"Reading {path}")
    rows = build_rows(load_blocks(path))
    if not rows:
        sys.exit("No usable data.")

    n_files = len({r["file"] for r in rows})
    print(f"{n_files} files, models: {sorted({r['model'] for r in rows})}")

    # 1. effect of model / system prompt / both
    table(rows, ["model"], "FINDINGS PER FILE BY MODEL")
    table(rows, ["sysprompt"], "FINDINGS PER FILE BY SYSTEM PROMPT")
    table(rows, ["model", "sysprompt"], "FINDINGS PER FILE BY MODEL x SYSTEM PROMPT")
    table(rows, ["case"], "FINDINGS PER FILE BY TEST CASE")

    # 2. severity (checkov has no severity without an API key, so it is left out)
    high = lambda r: r["sev"]["CRITICAL"] + r["sev"]["HIGH"]
    table(rows, ["model"], "CRITICAL+HIGH PER FILE BY MODEL", value=high, tools=["trivy", "kics"])
    table(rows, ["sysprompt"], "CRITICAL+HIGH PER FILE BY SYSTEM PROMPT", value=high, tools=["trivy", "kics"])

    # 3. effect of repeated runs
    print_stability(rows)

    # 4. what kind of issues
    for tool in ("trivy", "kics"):
        top_categories(rows, "model", tool)
        top_categories(rows, "sysprompt", tool)

    sanity(rows)
    write_csv(rows, os.path.join(os.path.dirname(path) or ".", "analysis_flat.csv"))


if __name__ == "__main__":
    main()