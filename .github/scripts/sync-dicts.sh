#!/usr/bin/env bash
set -euo pipefail

python3 - "$RUNNER_TEMP/dicts.zip" "$RUNNER_TEMP/dicts" <<'PY'
import os
from pathlib import Path
import shutil
import stat
import sys
from zipfile import ZipFile

zip_path = Path(sys.argv[1])
stage_dir = Path(sys.argv[2])
max_entry_bytes = int(os.environ.get("MAX_DICT_BYTES", str(200 * 1024 * 1024)))

# 上游文件名 -> 本库路径（仅同步本库已在使用的词库）
DICT_MAP = {
    "zi.pro.dict.yaml": Path("dicts/zi.pro.dict.yaml"),
    "jichu.pro.dict.yaml": Path("dicts/jichu.pro.dict.yaml"),
    "cuoyin.pro.dict.yaml": Path("dicts/cuoyin.pro.dict.yaml"),
    "diming.pro.dict.yaml": Path("dicts/diming.pro.dict.yaml"),
    "duoyin.pro.dict.yaml": Path("dicts/duoyin.pro.dict.yaml"),
    "mingren.pro.dict.yaml": Path("dicts/mingren.pro.dict.yaml"),
    "yiren.pro.dict.yaml": Path("dicts/yiren.pro.dict.yaml"),
    # 上游 mixed 即本库的 cn&en，仅词库名不同
    "mixed.dict.yaml": Path("dicts/cn&en.dict.yaml"),
}


def fail(msg: str) -> None:
    print(f"::error::{msg}", file=sys.stderr)
    sys.exit(1)


def validate_entry_path(filename: str) -> None:
    if not filename or filename.startswith("/") or "\\" in filename:
        fail(f"非法压缩包路径: {filename}")
    parts = Path(filename).parts
    if any(part in ("..", "") for part in parts):
        fail(f"检测到路径穿越条目: {filename}")


def validate_entry_type(info) -> None:
    unix_mode = (info.external_attr >> 16) & 0o170000
    if stat.S_ISLNK(unix_mode):
        fail(f"拒绝符号链接条目: {info.filename}")
    if info.is_dir():
        fail(f"拒绝目录条目: {info.filename}")
    if unix_mode != 0 and not stat.S_ISREG(unix_mode):
        fail(f"拒绝非常规文件条目: {info.filename} (mode={oct(unix_mode)})")


if not zip_path.is_file() or zip_path.is_symlink():
    fail(f"压缩包不存在或不是常规文件: {zip_path}")

stage_dir.mkdir(parents=True, exist_ok=True)
stage_root = stage_dir.resolve()
staged_files: dict[str, Path] = {}

with ZipFile(zip_path, "r") as archive:
    matched_infos = {}
    for info in archive.infolist():
        validate_entry_path(info.filename)
        if info.filename in DICT_MAP:
            if info.filename in matched_infos:
                fail(f"压缩包包含重复条目: {info.filename}")
            validate_entry_type(info)
            if info.file_size > max_entry_bytes:
                fail(f"条目超过大小上限 ({max_entry_bytes} bytes): {info.filename} ({info.file_size} bytes)")
            matched_infos[info.filename] = info

    for name in DICT_MAP:
        info = matched_infos.get(name)
        if info is None:
            fail(f"上游压缩包缺少 {name}")

        target = (stage_dir / name).resolve()
        if target.parent != stage_root:
            fail(f"解压目标逃逸临时目录: {name}")

        written = 0
        with archive.open(info, "r") as src_stream, open(target, "wb") as dst_stream:
            while True:
                chunk = src_stream.read(1024 * 1024)
                if not chunk:
                    break
                written += len(chunk)
                if written > max_entry_bytes:
                    fail(f"条目解压后超过大小上限 ({max_entry_bytes} bytes): {name}")
                dst_stream.write(chunk)

        if written == 0:
            fail(f"上游压缩包缺少 {name}")

        if not target.is_file() or target.is_symlink():
            fail(f"暂存文件不是常规文件: {name}")

        # 同步前的基本校验：必须是 Rime 词典
        has_name_header = False
        with open(target, "r", encoding="utf-8", errors="replace") as f:
            for idx, line in enumerate(f):
                if idx >= 20:
                    break
                if line.startswith("name: "):
                    has_name_header = True
                    break
        if not has_name_header:
            fail(f"{name} 不是有效的 Rime 词典")

        staged_files[name] = target

for name, dest in DICT_MAP.items():
    src_file = staged_files[name]
    if not src_file.is_file() or src_file.is_symlink():
        fail(f"源文件不是常规文件: {src_file}")
    if dest.is_symlink():
        fail(f"目标路径是符号链接，拒绝覆盖: {dest}")
    dest.parent.mkdir(parents=True, exist_ok=True)
    if name == "mixed.dict.yaml":
        # cn&en 保留本库的词典名
        replaced = False
        with open(src_file, "r", encoding="utf-8") as fin, open(dest, "w", encoding="utf-8", newline="") as fout:
            for line in fin:
                if not replaced and line.rstrip("\r\n") == "name: mixed":
                    ending = line[len("name: mixed"):]
                    fout.write("name: cn&en" + ending)
                    replaced = True
                else:
                    fout.write(line)
    else:
        shutil.copyfile(src_file, dest)
    print(f"updated {dest}")

with open(DICT_MAP["mixed.dict.yaml"], "r", encoding="utf-8") as f:
    for line in f:
        if line.startswith("name: "):
            print(line.rstrip("\r\n"))
            break
PY
