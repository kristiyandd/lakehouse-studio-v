"""Claude Code hooks that record and tell, never block; registered in .claude/settings.json, standard library only.

`command` appends every Bash and PowerShell command to `var/commands.jsonl` before it runs, with values after
`key=`, `token=`, `secret=` or `password=` (and `Bearer` tokens) masked: the audit trail of what Claude ran.
`denied` appends each permission denial (tool, reason, a hash of the input, never the input) to
`var/permission-denied.jsonl` for the Learn step. `notify` tells the owner that Claude waits (a permission
prompt, an idle prompt, a subagent that needs input) through the desktop: a balloon on Windows, `osascript` on
macOS, `notify-send` on Linux; the message goes as an argument or an environment variable, never inside a script.
Any error of its own is written to stderr and the hook exits 0, so a broken log never stops the work.
"""

import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
from collections.abc import Callable, Sequence
from datetime import UTC, datetime
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SECRET = re.compile(r"(?i)\b(\w*(?:key|token|secret|password)\w*\s*[=:]\s*)(\"[^\"]*\"|'[^']*'|\S+)")
BEARER = re.compile(r"(?i)\b(bearer\s+)\S+")
MASK = "***"
TITLE = "Claude Code"
WINDOWS_BALLOON = (
    "Add-Type -AssemblyName System.Windows.Forms; $n = New-Object System.Windows.Forms.NotifyIcon; "
    "$n.Icon = [System.Drawing.SystemIcons]::Information; $n.Visible = $true; "
    "$n.ShowBalloonTip(8000, $env:CLAUDE_NOTE_TITLE, $env:CLAUDE_NOTE, 'Info'); Start-Sleep -Seconds 9; $n.Dispose()"
)
MAC_SCRIPT = ("on run argv", "display notification (item 1 of argv) with title (item 2 of argv)", "end run")

type Spawn = Callable[[Sequence[str], dict[str, str]], None]


def masked(command: str) -> str:
    return BEARER.sub(rf"\g<1>{MASK}", SECRET.sub(rf"\g<1>{MASK}", command))


def _root() -> Path:
    return Path(os.environ.get("AUDIT_ROOT") or ROOT)


def _append(name: str, entry: dict[str, object]) -> None:
    path = _root() / "var" / name
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("a", encoding="utf-8") as out:
        out.write(json.dumps(entry, ensure_ascii=False) + "\n")


def _who(data: dict[str, object]) -> dict[str, object]:
    return {
        "at": datetime.now(UTC).isoformat(),
        "session": data.get("session_id"),
        "agent": data.get("agent_type") or "main",
        "tool": data.get("tool_name"),
    }


def log_command(data: dict[str, object]) -> None:
    tool_input = data.get("tool_input")
    command = tool_input.get("command") if isinstance(tool_input, dict) else None
    if isinstance(command, str):
        _append("commands.jsonl", {**_who(data), "command": masked(command)})


def log_denied(data: dict[str, object]) -> None:
    raw = json.dumps(data.get("tool_input"), sort_keys=True, default=str)
    digest = hashlib.sha256(raw.encode("utf-8")).hexdigest()[:16]
    _append("permission-denied.jsonl", {**_who(data), "reason": str(data.get("reason") or ""), "input": digest})


def _spawn(argv: Sequence[str], env: dict[str, str]) -> None:
    subprocess.Popen(  # noqa: S603
        list(argv), env={**os.environ, **env}, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL
    )


def notifier(
    message: str, title: str, platform: str, which: Callable[[str], str | None]
) -> tuple[list[str], dict[str, str]] | None:
    """The command that shows `message` on this desktop, or None when the platform has none."""
    if platform == "win32" and (shell := which("powershell.exe") or which("pwsh")):
        script = ["-NoProfile", "-NonInteractive", "-WindowStyle", "Hidden", "-Command", WINDOWS_BALLOON]
        return [shell, *script], {"CLAUDE_NOTE": message, "CLAUDE_NOTE_TITLE": title}
    if platform == "darwin" and (osascript := which("osascript")):
        lines = [arg for line in MAC_SCRIPT for arg in ("-e", line)]
        return [osascript, *lines, message, title], {}
    if (send := which("notify-send")) is not None:
        return [send, title, message], {}
    return None


def notify(data: dict[str, object], spawn: Spawn = _spawn) -> None:
    message = str(data.get("message") or "Claude is waiting for you")
    title = str(data.get("title") or TITLE)
    _append("notifications.jsonl", {**_who(data), "type": data.get("notification_type"), "message": message})
    found = notifier(message, title, sys.platform, shutil.which)
    if found is not None:
        spawn(*found)


HANDLERS: dict[str, Callable[[dict[str, object]], None]] = {
    "command": log_command,
    "denied": log_denied,
    "notify": notify,
}


def main(argv: list[str]) -> int:
    handler = HANDLERS.get(argv[0]) if argv else None
    if handler is None:
        return 0
    try:
        data = json.loads(sys.stdin.buffer.read().decode("utf-8") or "{}")
        if isinstance(data, dict):
            handler(data)
    except Exception as error:  # noqa: BLE001
        sys.stderr.write(f"audit hook {argv[0]} failed ({type(error).__name__}: {error})\n")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
