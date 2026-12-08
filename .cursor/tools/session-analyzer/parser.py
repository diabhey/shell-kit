#!/usr/bin/env python3
"""Cursor agent session analyzer.

Reads Cursor agent transcripts from
~/.cursor/projects/<project>/agent-transcripts/<id>/<id>.jsonl
and prints a list of sessions, a timeline, or a markdown digest.
"""
import argparse
import datetime as dt
import glob
import json
import os
import re
import sys

PROJECTS_DIR = os.path.expanduser("~/.cursor/projects")
USER_QUERY_RE = re.compile(r"<user_query>\s*(.*?)\s*</user_query>", re.S)
TAG_RE = re.compile(r"<[^>]+>.*?</[^>]+>", re.S)


def one_line(text, max_len):
    text = " ".join(str(text).split())
    return text if len(text) <= max_len else text[: max_len - 1] + "…"


def user_text(raw):
    match = USER_QUERY_RE.search(raw)
    if match:
        return match.group(1).strip()
    return TAG_RE.sub("", raw).strip()


def tool_summary(name, tool_input):
    if not isinstance(tool_input, dict):
        return name
    for key in ("command", "path", "file_path", "pattern", "query", "url", "glob_pattern"):
        value = tool_input.get(key)
        if value:
            return f"{name}: {one_line(value, 100)}"
    return name


def parse_session(path):
    events = []
    with open(path, encoding="utf-8") as handle:
        for line in handle:
            try:
                record = json.loads(line)
            except json.JSONDecodeError:
                continue
            if record.get("type") == "turn_ended":
                events.append(("end", record.get("status", "")))
                continue
            role = record.get("role")
            content = (record.get("message") or {}).get("content") or []
            if isinstance(content, str):
                content = [{"type": "text", "text": content}]
            for part in content:
                kind = part.get("type")
                if kind == "text" and part.get("text"):
                    text = part["text"]
                    events.append(("user" if role == "user" else "assistant",
                                   user_text(text) if role == "user" else text))
                elif kind == "tool_use":
                    events.append(("tool", tool_summary(part.get("name", "tool"), part.get("input"))))
    session_id = os.path.basename(os.path.dirname(path))
    project = os.path.basename(os.path.dirname(os.path.dirname(os.path.dirname(path))))
    first_prompt = next((text for kind, text in events if kind == "user" and text), "")
    return {
        "id": session_id,
        "project": project,
        "path": path,
        "modified": dt.datetime.fromtimestamp(os.path.getmtime(path)),
        "events": events,
        "first_prompt": first_prompt,
        "tools": sum(1 for kind, _ in events if kind == "tool"),
        "prompts": sum(1 for kind, _ in events if kind == "user"),
    }


def find_sessions():
    paths = glob.glob(os.path.join(PROJECTS_DIR, "*", "agent-transcripts", "*", "*.jsonl"))
    sessions = [parse_session(path) for path in paths]
    return sorted(sessions, key=lambda session: session["modified"], reverse=True)


def print_list(sessions, limit):
    if not sessions:
        print(f"No Cursor agent transcripts found in {PROJECTS_DIR}")
        return
    print(f"{'MODIFIED':<17} {'ID':<10} {'PROMPTS':>7} {'TOOLS':>5}  PROJECT / FIRST PROMPT")
    for session in sessions[:limit]:
        print(f"{session['modified']:%Y-%m-%d %H:%M} {session['id'][:8]:<10} "
              f"{session['prompts']:>7} {session['tools']:>5}  {one_line(session['project'], 40)}")
        print(f"{'':>43}{one_line(session['first_prompt'], 80)}")


def print_timeline(session, max_chars):
    print(f"Session:  {session['id']}")
    print(f"Project:  {session['project']}")
    print(f"Modified: {session['modified']:%Y-%m-%d %H:%M}")
    print(f"File:     {session['path']}")
    print(f"Prompts:  {session['prompts']}   Tool calls: {session['tools']}")
    print()
    labels = {"user": "USER", "assistant": "AGENT", "tool": "TOOL", "end": "END"}
    for kind, text in session["events"]:
        body = one_line(text, max_chars) if max_chars else text
        print(f"[{labels[kind]:<5}] {body}")


def print_digest(session):
    print(f"# Cursor session {session['id'][:8]}")
    print()
    print(f"- Project: `{session['project']}`")
    print(f"- Last modified: {session['modified']:%Y-%m-%d %H:%M}")
    print(f"- Prompts: {session['prompts']}, tool calls: {session['tools']}")
    print()
    turn = 0
    for kind, text in session["events"]:
        if kind == "user":
            turn += 1
            print(f"## Turn {turn}")
            print()
            print("**User:** " + one_line(text, 500))
            print()
        elif kind == "tool":
            print(f"- `{one_line(text, 120)}`")
        elif kind == "assistant":
            print()
            print("**Agent:** " + one_line(text, 500))
            print()


def main():
    parser = argparse.ArgumentParser(description="Analyze Cursor agent sessions")
    parser.add_argument("session_id", nargs="?", help="Session id or prefix")
    parser.add_argument("--list", action="store_true", help="List sessions, newest first")
    parser.add_argument("--latest", action="store_true", help="Analyze the most recent session")
    parser.add_argument("--digest", action="store_true", help="Print a markdown digest")
    parser.add_argument("--limit", type=int, default=20, help="Sessions to show with --list")
    parser.add_argument("--max-chars", type=int, default=200,
                        help="Cut timeline lines to this length (0 = no limit)")
    args = parser.parse_args()

    sessions = find_sessions()
    if args.list or not (args.latest or args.session_id):
        print_list(sessions, args.limit)
        return 0

    if args.latest:
        matches = sessions[:1]
    else:
        matches = [session for session in sessions if session["id"].startswith(args.session_id)]
    if not matches:
        print(f"No session matches '{args.session_id}'", file=sys.stderr)
        return 1
    if len(matches) > 1:
        print(f"'{args.session_id}' matches {len(matches)} sessions; use a longer prefix",
              file=sys.stderr)
        return 1

    if args.digest:
        print_digest(matches[0])
    else:
        print_timeline(matches[0], args.max_chars)
    return 0


if __name__ == "__main__":
    sys.exit(main())
