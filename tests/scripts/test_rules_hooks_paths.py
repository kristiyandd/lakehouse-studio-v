import importlib
import itertools
import sys
import time
from pathlib import Path
from types import ModuleType

import pytest

ROOT = Path(__file__).resolve().parents[2]


def _hooks() -> ModuleType:
    sys.path.insert(0, str(ROOT / "scripts"))
    try:
        return importlib.import_module("rules_hooks")
    finally:
        sys.path.remove(str(ROOT / "scripts"))


HOOKS = _hooks()
FOLDERS = ("api/app", "api/lib", "api/config", "api/db/migrate", "api/packs", "web/src")


def _relative(path: str) -> str | None:
    result: str | None = HOOKS._relative({"tool_input": {"file_path": path}})
    return result


def _spellings(folder: str) -> list[str]:
    flips = [folder, folder.upper(), folder.title(), folder.swapcase()]
    return [*flips, *(f"{spelled}{suffix}" for spelled in flips[:2] for suffix in (" ", ".", " .", ". "))]


SPELLED = [(folder, spelled) for folder in FOLDERS for spelled in _spellings(folder)]


@pytest.mark.parametrize(("folder", "spelled"), SPELLED)
def test_any_spelling_of_a_product_folder_stays_product_code(folder: str, spelled: str) -> None:
    relative = _relative((ROOT / spelled / "orders" / "x.rb").as_posix())
    assert relative is not None
    assert relative.casefold().startswith(HOOKS.GUARDED)
    assert relative.casefold().startswith(folder)


@pytest.mark.parametrize(
    "top",
    ["docs", "tests", "scripts", "web/e2e", "web/tests", "notes", "api/spec", "api/db", "api/bin", "api/vendor"],
)
def test_other_folders_never_count_as_product_code(top: str) -> None:
    relative = _relative((ROOT / top / "orders" / "x.rb").as_posix())
    assert relative is not None
    assert not relative.casefold().startswith(HOOKS.GUARDED)


UNITS = ("api", "src", "src.", "\\api", "/src ", "\\\\", "//", "\\??", "a", "\\api\\", '"src', " .", " ", ".", "api:")
HEADS = ("", "api", "src:", "/api:", '"D:api', "\\\\?\\")
PATTERNS = ["SAFE", "DEVICE_PREFIX", "MAYBE_GUARDED", "DRIVE_RELATIVE", "OFF_DRIVE", "SEPARATORS", "SHORT"]


@pytest.mark.parametrize("name", PATTERNS)
def test_hook_patterns_stay_linear_on_long_model_text(name: str) -> None:
    pattern = getattr(HOOKS, name)
    for head in HEADS:
        for unit in UNITS:
            text = head + unit * (20_000 // len(unit))
            start = time.perf_counter()
            pattern.search(text)
            assert time.perf_counter() - start < 0.05, (name, head, unit)


def test_collapsing_dot_dot_parts_stays_linear() -> None:
    start = time.perf_counter()
    HOOKS._collapsed("a\\" * 50_000 + "..\\" * 50_000)
    assert time.perf_counter() - start < 0.2


def _check(path: str, cwd: Path = ROOT) -> str | None:
    result: str | None = HOOKS._relative({"cwd": str(cwd), "tool_input": {"file_path": path}})
    return result


REPO_TAIL = str(ROOT.relative_to(ROOT.anchor))


@pytest.mark.parametrize(
    "path",
    [
        rf"\\localhost\D$\{REPO_TAIL}\api::$INDEX_ALLOCATION\app\x.rb",
        rf"\\?\Volume{{db20202c-0000-0000-0000-000000000000}}\{REPO_TAIL}\api\app::$INDEX_ALLOCATION\x.rb",
        rf"\\?\UNC\localhost\D$\{REPO_TAIL}\web\src:$I30:$INDEX_ALLOCATION\x.ts",
        rf"\??\{ROOT}\api\app\x.rb",
        rf"\\localhost\D$\{REPO_TAIL}\.\api\config\routes.rb",
        rf"\\localhost\D$\{REPO_TAIL}\x\..\api\lib\a.rb",
        rf"\\localhost\D$\{REPO_TAIL}\web\.\src\a.ts",
        rf"\\?\UNC\localhost\D$\{REPO_TAIL}\api\db\migrate\20261222000000_a.rb",
        r"\\localhost\D$\WorkEnv\TEMPLA~1\api\app\a.rb",
        r"\\nas\backup" + "\\" + ROOT.name + r"\api\packs\orders\a.rb",
    ],
)
def test_off_drive_paths_into_this_repo_are_odd(path: str) -> None:
    assert _check(path) == HOOKS.ODD_PLACE


def test_a_relative_path_from_an_off_drive_cwd_is_checked_too() -> None:
    assert _check("api/app/a.rb", Path(r"\\localhost\D$" + "\\" + REPO_TAIL)) == HOOKS.ODD_PLACE


PARTS = (".", "..", "x", "api", "app", "db", "migrate", "web", "src", ROOT.name)


def _landed(path: tuple[str, ...]) -> list[str]:
    landed: list[str] = []
    for part in path:
        landed = landed[:-1] if part == ".." else landed if part == "." else [*landed, part]
    return landed


def _is_product(landed: list[str]) -> bool:
    folders = [tuple(folder.split("/")) for folder in FOLDERS]
    return any(
        landed[index] == ROOT.name and tuple(landed[index + 1 : index + 1 + len(folder)]) == folder
        for index in range(len(landed))
        for folder in folders
    )


OFF_DRIVE_SPELLINGS = [path for size in (2, 3, 4) for path in itertools.product(PARTS, repeat=size)][::7]


def test_any_off_drive_spelling_lands_in_product_code_exactly_when_it_should() -> None:
    wrong = [
        path
        for path in OFF_DRIVE_SPELLINGS
        if (_check(r"\\nas\share" + "\\" + "\\".join(path)) == HOOKS.ODD_PLACE) is not _is_product(_landed(path))
    ]
    assert len(OFF_DRIVE_SPELLINGS) > 1000
    assert wrong == []


@pytest.mark.parametrize(
    "path",
    [
        r"\\wsl.localhost\Ubuntu\home\u\other\api\app\main.rb",
        r"\\nas\share\other\web\src\main.ts",
        "//nas/share/api/app/x.rb",
        r"\\wsl.localhost\Ubuntu\home\u\proj~old\api\app\main.rb",
        r"\\nas\share\docs~old\web\src\a.ts",
    ],
)
def test_off_drive_paths_elsewhere_are_not_ours(path: str) -> None:
    assert _check(path) is None


def test_a_stream_suffix_does_not_hide_the_product_folder(monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr(Path, "resolve", lambda self, *_args, **_kwargs: self)
    assert _check(str(ROOT / "api::$INDEX_ALLOCATION" / "app" / "x.rb")) == "api/app/x.rb"


@pytest.mark.parametrize(
    "path", ["docs/api/app/x.md", "web/srcmap.ts", "api/application.rb", "api/apps/a.rb", "apifoo/app/a.rb"]
)
def test_folders_that_only_look_like_product_code_are_not(path: str) -> None:
    relative = _check(str(ROOT / path))
    assert relative is not None
    assert not relative.casefold().startswith(HOOKS.GUARDED)


def test_relative_paths_follow_the_cwd(tmp_path: Path) -> None:
    assert _check("src/x.ts", ROOT / "web") == "web/src/x.ts"
    assert _check("app/models/x.rb", ROOT / "api") == "api/app/models/x.rb"
    assert _check("src/x.ts", tmp_path) is None
