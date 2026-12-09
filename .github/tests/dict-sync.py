"""Exercise the production sync script on temporary archives, without network or Git."""
import os
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory
from zipfile import ZipFile

SYNC = Path(__file__).resolve().parents[1] / "scripts" / "sync-dicts.sh"
NAMES = ("zi.pro", "jichu.pro", "cuoyin.pro", "diming.pro", "duoyin.pro", "mingren.pro", "yiren.pro", "mixed")


def exercise(root, *, missing=None):
    runner, checkout = root / "runner", root / "checkout"
    output = checkout / "dicts"
    runner.mkdir(parents=True)
    output.mkdir(parents=True)
    expected = {}
    with ZipFile(runner / "dicts.zip", "w") as archive:
        for name in NAMES:
            if name == missing:
                continue
            body = f"---\nname: {name.split('.')[0]}\n...\n示例\tshi li\n"
            archive.writestr(f"{name}.dict.yaml", body)
            dest = "cn&en" if name == "mixed" else name
            expected[f"{dest}.dict.yaml"] = body.replace("name: mixed", "name: cn&en")
        archive.writestr("unused.dict.yaml", "---\nname: unused\n...\n")
    result = subprocess.run(["bash", str(SYNC)], cwd=checkout, env={"PATH": os.environ["PATH"], "RUNNER_TEMP": str(runner)})
    if missing:
        assert result.returncode != 0 and not list(output.iterdir()), "incomplete archive was accepted"
    else:
        result.check_returncode()
        assert not (runner / "dicts" / "unused.dict.yaml").exists(), "unexpected file was extracted"
        assert {p.name: p.read_text(encoding="utf-8") for p in output.iterdir()} == expected


with TemporaryDirectory() as temp:
    exercise(Path(temp) / "complete")
    exercise(Path(temp) / "missing", missing="zi.pro")
print("Dictionary sync fixture passed.")
