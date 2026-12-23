import os
import random
import re
import shutil
import subprocess
import sys
from collections.abc import Mapping
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PRIVATE = re.compile(
    r"(?:_KEY|_TOKEN|_SECRET|_PASSWORD|DATABASE_URL|SECRET_KEY_BASE|_CREDENTIALS|MAX_USD)$", re.IGNORECASE
)
NPM = "npm.cmd" if os.name == "nt" else "npm"
RUBY = "ruby"
DOCKER = ["docker", "compose", "run", "--rm", "-T", "api"]


def ci_env(environ: Mapping[str, str]) -> dict[str, str]:
    """The environment CI sees: no keys, tokens or owner settings, so a test that needs one fails here first."""
    env = {k: v for k, v in environ.items() if not PRIVATE.search(k)}
    env["CI"] = "true"
    env["RAILS_ENV"] = "test"
    return env


def checks(root: Path, seed: int) -> list[tuple[str, list[str], Path]]:
    """Unit tiers only: RSpec and Vitest in a seeded random order. Playwright needs the compose stack: CI's own job."""
    order = ["bin/rspec", "--order", f"rand:{seed}"]
    if shutil.which(RUBY) is not None:
        found = [(f"api specs in random order, without private env (seed {seed})", [RUBY, *order], root / "api")]
    else:
        found = [(f"api specs in random order, in the compose api container (seed {seed})", [*DOCKER, *order], root)]
    if (root / "web" / "package.json").is_file():
        vitest = [NPM, "--prefix", str(root / "web"), "test", "--", "--run", "--sequence.shuffle"]
        vitest.append(f"--sequence.seed={seed}")
        found.append((f"web unit tests in random order (seed {seed})", vitest, root))
    return found


def _run(title: str, command: list[str], cwd: Path) -> bool:
    sys.stdout.write(f"ci-check: {title}\n")
    sys.stdout.flush()
    result = subprocess.run(command, cwd=cwd, env=ci_env(os.environ), check=False)  # noqa: S603
    if result.returncode != 0:
        sys.stdout.write(f"ci-check: FAILED {title}\n")
    return result.returncode == 0


def main() -> int:
    seed = random.SystemRandom().randrange(1, 1_000_000)
    results = [_run(title, command, cwd) for title, command, cwd in checks(ROOT, seed)]
    return 0 if all(results) else 1


if __name__ == "__main__":
    raise SystemExit(main())
