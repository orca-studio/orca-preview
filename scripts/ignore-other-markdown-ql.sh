#!/usr/bin/env bash
#
# ignore-other-markdown-ql.sh
#
# 找出所有「声明了 Markdown 类型」的 Quick Look 预览扩展，
# 除本项目自己的扩展外，默认只列出匹配的扩展。macOS 仍会自行选择 Quick Look 提供方。
#
#   ./ignore-other-markdown-ql.sh --apply    # 停用匹配的其他扩展
#   ./ignore-other-markdown-ql.sh --dry-run  # 只列出会被处理的扩展，不改动
#   ./ignore-other-markdown-ql.sh --restore  # 把所有匹配的扩展设为 use，无法还原各自的历史状态
#
set -euo pipefail

# 本项目扩展的 bundle id（不要 ignore 自己）
SELF_ID="orca-studio.preview.quicklook"

# 判定为 markdown 扩展的 UTI 关键字（大小写不敏感，子串匹配）
MARKDOWN_UTIS_REGEX='markdown|\.md$|net\.daringfireball'

MODE="dry"
case "${1:-}" in
  --apply) MODE="apply" ;;
  --dry-run) MODE="dry" ;;
  --restore) MODE="restore" ;;
  -h|--help) grep '^#' "$0" | cut -c3-; exit 0 ;;
  "") ;;
  *) echo "未知参数: $1" >&2; exit 1 ;;
esac

# pluginkit 详细列表；每条记录最后一个以 / 开头的字段是 bundle 路径。
# 逐行解析：取 bundle id（形如 id(version)）与路径。
records="$(pluginkit -mAvvv -p com.apple.quicklook.preview 2>/dev/null || true)"

if [[ -z "$records" ]]; then
  echo "未发现任何 Quick Look 预览扩展。"
  exit 0
fi

found=0
changed=0

while IFS= read -r line; do
  [[ -z "$line" ]] && continue

  # bundle id：第一个含 "(" 的字段，去掉版本号 "(x.y)"
  bid="$(printf '%s\n' "$line" | grep -oE '[A-Za-z0-9][A-Za-z0-9._-]+\([^)]*\)' | head -1 | sed -E 's/\(.*//' || true)"
  # bundle 路径：行内最后一个 / 开头的绝对路径
  bpath="$(printf '%s\n' "$line" | grep -oE '/[^ ]+' | tail -1 || true)"

  [[ -z "$bid" || -z "$bpath" ]] && continue

  plist="$bpath/Contents/Info.plist"
  [[ -f "$plist" ]] || continue

  # 取出该扩展声明的 QLSupportedContentTypes，判断是否包含 markdown 类型
  types="$(plutil -extract NSExtension.NSExtensionAttributes.QLSupportedContentTypes json -o - "$plist" 2>/dev/null || true)"
  [[ -z "$types" ]] && continue
  printf '%s' "$types" | grep -qiE "$MARKDOWN_UTIS_REGEX" || continue

  # 跳过自己
  if [[ "$bid" == "$SELF_ID" ]]; then
    echo "跳过（本项目扩展）: $bid"
    continue
  fi

  found=$((found+1))

  case "$MODE" in
    dry)
      echo "将 ignore: $bid"
      echo "    路径: $bpath"
      ;;
    restore)
      echo "恢复 use: $bid"
      pluginkit -e use -i "$bid" && changed=$((changed+1)) || echo "  ⚠︎ 失败: $bid" >&2
      ;;
    apply)
      echo "ignore: $bid"
      pluginkit -e ignore -i "$bid" && changed=$((changed+1)) || echo "  ⚠︎ 失败: $bid" >&2
      ;;
  esac
done <<< "$records"

echo "----------------------------------------"
echo "匹配到的其他 markdown 扩展: $found 个"

if [[ "$MODE" == "dry" ]]; then
  echo "（dry-run，未做任何改动）"
  exit 0
fi

echo "已处理: $changed 个"

# 确保自己的扩展是 use 状态
if [[ "$MODE" == "apply" ]]; then
  pluginkit -e use -i "$SELF_ID" 2>/dev/null && echo "已启用本项目扩展: $SELF_ID" || true
fi

# 刷新 Quick Look 缓存
echo "刷新 Quick Look 缓存..."
qlmanage -r >/dev/null 2>&1 || true
qlmanage -r cache >/dev/null 2>&1 || true
echo "完成。可选中 .md 文件按空格键验证。"
