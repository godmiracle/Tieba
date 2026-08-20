#!/usr/bin/env bash

set -euo pipefail

script_directory="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
project_file="${script_directory}/../Tieba.xcodeproj/project.pbxproj"

usage() {
    cat <<'EOF'
用法：
  ./scripts/bump_version.sh feature [--dry-run]  # 新功能，递增次版本号
  ./scripts/bump_version.sh fix [--dry-run]      # 修复，递增修订版本号
  ./scripts/bump_version.sh build [--dry-run]    # 仅递增 Build 号
EOF
}

if [[ "$#" -lt 1 || "$#" -gt 2 ]]; then
    usage >&2
    exit 2
fi

mode="$1"
dry_run=false
if [[ "$#" -eq 2 ]]; then
    if [[ "$2" != "--dry-run" ]]; then
        usage >&2
        exit 2
    fi
    dry_run=true
fi

if [[ ! -f "$project_file" ]]; then
    echo "找不到 Xcode 工程配置：$project_file" >&2
    exit 1
fi

setting_count() {
    local key="$1"
    local value="$2"
    local file="$3"
    awk -v key="$key" -v value="$value" '$1 == key && $3 == value ";" { count++ } END { print count + 0 }' "$file"
}

current_version="$(sed -n 's/.*MARKETING_VERSION = \([^;]*\);.*/\1/p' "$project_file" | head -n 1)"
current_build="$(sed -n 's/.*CURRENT_PROJECT_VERSION = \([^;]*\);.*/\1/p' "$project_file" | head -n 1)"

if [[ ! "$current_version" =~ ^[0-9]+\.[0-9]+(\.[0-9]+)?$ ]]; then
    echo "当前营销版本不是支持的数字格式：$current_version" >&2
    exit 1
fi
if [[ ! "$current_build" =~ ^[0-9]+$ ]]; then
    echo "当前 Build 号不是数字：$current_build" >&2
    exit 1
fi

IFS='.' read -r major minor patch <<< "$current_version"
patch="${patch:-0}"
new_build=$((current_build + 1))

case "$mode" in
    feature)
        new_version="${major}.$((minor + 1))"
        ;;
    fix)
        new_version="${major}.${minor}.$((patch + 1))"
        ;;
    build)
        new_version="$current_version"
        ;;
    *)
        usage >&2
        exit 2
        ;;
esac

marketing_count="$(setting_count MARKETING_VERSION "$current_version" "$project_file")"
build_count="$(setting_count CURRENT_PROJECT_VERSION "$current_build" "$project_file")"
if [[ "$marketing_count" -eq 0 || "$build_count" -eq 0 ]]; then
    echo "工程中未找到可统一更新的版本配置，已停止。" >&2
    exit 1
fi

temporary_file="$(mktemp "${TMPDIR:-/tmp}/tieba-pbxproj.XXXXXX")"
trap 'rm -f "$temporary_file"' EXIT

perl -0pe "s/\\QMARKETING_VERSION = ${current_version};\\E/MARKETING_VERSION = ${new_version};/g; s/\\QCURRENT_PROJECT_VERSION = ${current_build};\\E/CURRENT_PROJECT_VERSION = ${new_build};/g" "$project_file" > "$temporary_file"

if [[ "$(setting_count MARKETING_VERSION "$new_version" "$temporary_file")" -ne "$marketing_count" || "$(setting_count CURRENT_PROJECT_VERSION "$new_build" "$temporary_file")" -ne "$build_count" ]]; then
    echo "版本配置更新数量不一致，已停止且未修改工程。" >&2
    exit 1
fi

echo "Tieba 版本：${current_version} (${current_build}) -> ${new_version} (${new_build})"
if [[ "$dry_run" == true ]]; then
    echo "仅预览，未修改工程文件。"
else
    mv "$temporary_file" "$project_file"
    echo "已更新：$project_file"
fi
