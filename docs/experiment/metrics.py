#!/usr/bin/env python3
"""Collect pi run metrics for this fork's cards. Session: OCR dictionary app, 2026-12-07."""

import json
import subprocess
import sys
from collections import Counter
from datetime import datetime
from pathlib import Path

RUNS = Path("docs/experiment/pi-runs")


def parse_run(stem: str) -> dict:
    log = RUNS / f"{stem}.jsonl"
    if not log.exists() and (RUNS / f"{stem}.jsonl.gz").exists():
        import gzip
        import shutil
        with gzip.open(RUNS / f"{stem}.jsonl.gz", "rb") as src, open(log, "wb") as dst:
            shutil.copyfileobj(src, dst)
    usage = Counter()
    cost = 0.0
    tools = Counter()
    turns = 0
    final_text = []
    messages = 0
    if not log.exists():
        return {"error": f"{log} missing"}
    for line in log.read_text(errors="replace").splitlines():
        line = line.strip()
        if not line.startswith("{"):
            continue
        try:
            event = json.loads(line)
        except json.JSONDecodeError:
            continue
        kind = event.get("type")
        if kind == "message_end":
            messages += 1
            message = event.get("message") or {}
            u = message.get("usage") or event.get("usage") or {}
            for key in ("input", "output", "cacheRead", "cacheWrite", "totalTokens"):
                usage[key] += int(u.get(key) or 0)
            c = u.get("cost") or {}
            if isinstance(c, dict):
                cost += float(c.get("total") or 0)
            role = message.get("role")
            if role == "assistant":
                content = message.get("content")
                if isinstance(content, str) and content.strip():
                    final_text = [content]
                elif isinstance(content, list):
                    texts = [b.get("text", "") for b in content if isinstance(b, dict) and b.get("type") == "text"]
                    if any(t.strip() for t in texts):
                        final_text = texts
        elif kind == "turn_end":
            turns += 1
        elif kind == "message_update":
            event_body = event.get("assistantMessageEvent") or {}
            if event_body.get("type") == "toolcall_start":
                name = event_body.get("toolName")
                if name:
                    tools[name] += 1
    start, end = RUNS / f"{stem}.start", RUNS / f"{stem}.end"
    seconds = None
    if start.exists() and end.exists():
        fmt = "%Y-%m-%dT%H:%M:%S%z"
        seconds = (
            datetime.strptime(end.read_text().strip(), fmt) - datetime.strptime(start.read_text().strip(), fmt)
        ).total_seconds()
    return {
        "messages": messages,
        "turns": turns,
        "tools": dict(tools),
        "usage": dict(usage),
        "cost_usd": round(cost, 4),
        "seconds": seconds,
        "final_text": "\n".join(final_text).strip(),
    }


def diff_stat() -> str:
    try:
        out = subprocess.run(
            ["git", "diff", "--stat", "HEAD"], capture_output=True, text=True, check=False
        ).stdout.strip()
        untracked = subprocess.run(
            ["git", "ls-files", "--others", "--exclude-standard"], capture_output=True, text=True, check=False
        ).stdout.strip()
        return out + ("\n\nuntracked:\n" + untracked if untracked else "")
    except Exception as exc:  # pragma: no cover
        return f"diff failed: {exc}"


if __name__ == "__main__":
    stems = sys.argv[1:] or [p.stem for p in sorted(RUNS.glob("*.jsonl"))]
    for stem in stems:
        result = parse_run(stem)
        print(f"## {stem}")
        for key, value in result.items():
            if key == "final_text":
                continue
            print(f"- {key}: {value}")
        text = result.get("final_text") or ""
        if text:
            print("- final message (first 40 lines):")
            for line in text.splitlines()[:40]:
                print(f"    {line}")
        print()
    print("## diff")
    print(diff_stat())
