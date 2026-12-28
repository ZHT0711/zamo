"""Exercise the production sync script on temporary archives, without network or Git."""
import os
from pathlib import Path
import stat
import subprocess
from tempfile import TemporaryDirectory
from zipfile import ZipFile, ZipInfo

SYNC = Path(__file__).resolve().parents[1] / "scripts" / "sync-dicts.sh"
NAMES = ("zi.pro", "jichu.pro", "cuoyin.pro", "diming.pro", "duoyin.pro", "mingren.pro", "yiren.pro", "mixed")


def write_regular(archive: ZipFile, filename: str, body: str) -> None:
    info = ZipInfo(filename)
    info.external_attr = (stat.S_IFREG | 0o644) << 16
    archive.writestr(info, body)


def exercise(root, *, missing=None, symlink_entry=None, traversal_entry=None, max_dict_bytes=None):
    runner, checkout = root / "runner", root / "checkout"
    output = checkout / "dicts"
    runner.mkdir(parents=True)
    output.mkdir(parents=True)
    expected = {}
    secret = root / "secret.txt"
    secret.write_text("---\nname: leaked\n...\nSECRET_TOKEN\n", encoding="utf-8")

    with ZipFile(runner / "dicts.zip", "w") as archive:
        for name in NAMES:
            if name == missing:
                continue
            filename = f"{name}.dict.yaml"
            if name == symlink_entry:
                info = ZipInfo(filename)
                info.create_system = 3
                info.external_attr = (stat.S_IFLNK | 0o777) << 16
                archive.writestr(info, str(secret))
                continue
            body = f"---\nname: {name.split('.')[0]}\n...\n示例\tshi li\n"
            write_regular(archive, filename, body)
            dest = "cn&en" if name == "mixed" else name
            expected[f"{dest}.dict.yaml"] = body.replace("name: mixed", "name: cn&en")
        if traversal_entry:
            write_regular(archive, traversal_entry, "---\nname: evil\n...\n")
        write_regular(archive, "unused.dict.yaml", "---\nname: unused\n...\n")

    env = {"PATH": os.environ["PATH"], "RUNNER_TEMP": str(runner)}
    if max_dict_bytes is not None:
        env["MAX_DICT_BYTES"] = str(max_dict_bytes)

    result = subprocess.run(["bash", str(SYNC)], cwd=checkout, env=env)
    should_fail = any(x is not None for x in (missing, symlink_entry, traversal_entry, max_dict_bytes))
    if should_fail:
        assert result.returncode != 0 and not list(output.iterdir()), "unsafe or incomplete archive was accepted"
    else:
        result.check_returncode()
        assert not (runner / "dicts" / "unused.dict.yaml").exists(), "unexpected file was extracted"
        assert {p.name: p.read_text(encoding="utf-8") for p in output.iterdir()} == expected


with TemporaryDirectory() as temp:
    base = Path(temp)
    exercise(base / "complete")
    exercise(base / "missing", missing="zi.pro")
    exercise(base / "symlink", symlink_entry="zi.pro")
    exercise(base / "traversal", traversal_entry="../evil.dict.yaml")
    exercise(base / "oversized", max_dict_bytes=16)
print("Dictionary sync fixture passed.")
