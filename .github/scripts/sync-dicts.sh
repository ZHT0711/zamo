#!/usr/bin/env bash
set -euo pipefail
src="$RUNNER_TEMP/dicts"
# 上游文件名 -> 本库路径（仅同步本库已在使用的词库）
declare -A MAP=(
  ["zi.pro.dict.yaml"]="dicts/zi.pro.dict.yaml"
  ["jichu.pro.dict.yaml"]="dicts/jichu.pro.dict.yaml"
  ["cuoyin.pro.dict.yaml"]="dicts/cuoyin.pro.dict.yaml"
  ["diming.pro.dict.yaml"]="dicts/diming.pro.dict.yaml"
  ["duoyin.pro.dict.yaml"]="dicts/duoyin.pro.dict.yaml"
  ["mingren.pro.dict.yaml"]="dicts/mingren.pro.dict.yaml"
  ["yiren.pro.dict.yaml"]="dicts/yiren.pro.dict.yaml"
  # 上游 mixed 即本库的 cn&en，仅词库名不同
  ["mixed.dict.yaml"]="dicts/cn&en.dict.yaml"
)

# 只解压上面列出的词库，不展开未使用的上游文件。
mkdir -p "$src"
unzip -o -q "$RUNNER_TEMP/dicts.zip" "${!MAP[@]}" -d "$src"

for name in "${!MAP[@]}"; do
  dest="${MAP[$name]}"
  if [[ ! -s "$src/$name" ]]; then
    echo "::error::上游压缩包缺少 $name"
    exit 1
  fi
  # 同步前的基本校验：必须是 Rime 词典
  head -n 20 "$src/$name" | grep -q '^name: ' || {
    echo "::error::$name 不是有效的 Rime 词典"; exit 1; }
  cp -f "$src/$name" "$dest"
  echo "updated $dest"
done

# cn&en 保留本库的词典名
sed -i 's/^name: mixed$/name: cn\&en/' "dicts/cn&en.dict.yaml"
grep -m1 '^name: ' "dicts/cn&en.dict.yaml"
