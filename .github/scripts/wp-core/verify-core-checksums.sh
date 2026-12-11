#!/usr/bin/env bash
# 作業ツリーのWordPress本体が、公式配布物と1バイトも違わないことを検証する。
#
# npm側の「ビルド検証」に相当する、この仕組みの中核の安全装置。
# 更新PRを作る側と自動マージする側の両方から呼ぶ。不一致・欠落・想定外ファイルが
# 1件でもあれば失敗させる（fail-closed）。
#
# 使い方: verify-core-checksums.sh <version> [検証対象のディレクトリ]
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=./lib.sh
source "${script_dir}/lib.sh"

# 応答が途中で切れていた場合に「照合すべきファイルが少ないから全部一致した」と
# 誤判定しないための下限。実際の対象は約3000ファイルある
readonly MINIMUM_EXPECTED_FILES=1000

version="${1:?検証するバージョンを指定してください}"
target_dir="${2:-.}"

work_dir="$(mktemp -d)"
trap 'rm -rf "$work_dir"' EXIT

checksums="${work_dir}/checksums.tsv"
wp_core_fetch_checksums "$version" > "$checksums"

expected_count="$(wc -l < "$checksums")"
if [ "$expected_count" -lt "$MINIMUM_EXPECTED_FILES" ]; then
  echo "::error::${version} の照合対象が ${expected_count} 件しかありません。応答が不完全な可能性があります" >&2
  exit 1
fi

cd "$target_dir"

# --- 1. 公式のmd5と全ファイルを照合する ---
# 1ファイルずつプロセスを起こすと3000回になるため md5sum -c にまとめて渡す。
# 欠落しているファイルも FAILED として報告される
md5sum_list="${work_dir}/md5sum.txt"
awk -F'\t' '{ printf "%s  %s\n", $2, $1 }' "$checksums" > "$md5sum_list"

mismatched="${work_dir}/mismatched.txt"
if md5sum -c --quiet "$md5sum_list" > "$mismatched" 2>&1; then
  : # 全一致
fi
# md5sum は末尾に集計行（WARNING: N computed checksum did NOT match）も出すため、
# 件数は FAILED 行だけを数える
mismatched_count="$(grep -c ': FAILED' "$mismatched" || true)"

# --- 2. wp-admin / wp-includes に公式配布物に無いファイルが無いことを確認する ---
# この2ディレクトリはコアが100%所有しており、リポジトリ側の独自ファイルは1件も無い
# （事前の調査で確認済み）。ここに知らないファイルがあるということは、
# 差し替えが不完全か、意図しないものが混ざっているということなので通さない
unexpected="${work_dir}/unexpected.txt"
{
  find wp-admin wp-includes -type f | LC_ALL=C sort > "${work_dir}/actual.txt"
  awk -F'\t' '$1 ~ /^wp-(admin|includes)\// { print $1 }' "$checksums" | LC_ALL=C sort > "${work_dir}/expected.txt"
  LC_ALL=C comm -23 "${work_dir}/actual.txt" "${work_dir}/expected.txt" > "$unexpected"
}
unexpected_count="$(grep -c . "$unexpected" || true)"

if [ "$mismatched_count" -eq 0 ] && [ "$unexpected_count" -eq 0 ]; then
  echo "WordPress ${version} (${WP_CORE_LOCALE}) の公式配布物と一致しました（${expected_count}ファイル）"
  exit 0
fi

echo "::error::WordPress ${version} (${WP_CORE_LOCALE}) の公式配布物と一致しません" >&2
if [ "$mismatched_count" -ne 0 ]; then
  echo "不一致または欠落: ${mismatched_count}件" >&2
  grep ': FAILED' "$mismatched" | head -n 20 >&2
fi
if [ "$unexpected_count" -ne 0 ]; then
  echo "公式配布物に無いファイル: ${unexpected_count}件" >&2
  head -n 20 "$unexpected" >&2
fi
exit 1
