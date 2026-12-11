#!/usr/bin/env bash
# 自動更新の対象バージョンを解決する。
#
# 対象にするのは「現行と同じ MAJOR.MINOR の中で最大のpatch」だけ。
# major・minor（6.9 → 7.0 など）は動作確認が必要なため自動化せず、従来どおり人が判断する。
#
# 出力（$GITHUB_OUTPUT、無ければ標準出力）:
#   current_version=6.9.6
#   target_version=6.9.7   … 更新が無い場合は空
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=./lib.sh
source "${script_dir}/lib.sh"

readonly VERSION_FILE='wp-includes/version.php'

current_version="$(wp_core_read_version_var "$VERSION_FILE" wp_version)"
if [ -z "$current_version" ]; then
  echo "::error::${VERSION_FILE} から現行バージョンを読み取れませんでした" >&2
  exit 1
fi

# 6.9.6 → 6.9 / 6.9 → 6.9。WPは各系列の初回リリースだけpatchを持たない（6.9 のような）形になる
case "$current_version" in
  *.*.*) release_branch="${current_version%.*}" ;;
  *.*)   release_branch="$current_version" ;;
  *)
    echo "::error::現行バージョンを解釈できません: ${current_version}" >&2
    exit 1
    ;;
esac

# 全リリースのステータス一覧（latest / outdated / insecure）を取得する。
# version-check APIではなくこちらを使うのは、version-check がja版のオファーを最新系列に
# しか返さず、6.9系のような旧系列の最新patchを取得できないため
stable_check="$(curl -fsS --max-time "$WP_CORE_CURL_TIMEOUT" "$WP_CORE_STABLE_CHECK_URL")"

# 同じ系列に属するバージョンだけを抜き出す。startswith の末尾のドットが
# 6.9 系を探しているときに 6.90 系を拾わないための境界になっている
branch_versions="$(
  printf '%s' "$stable_check" \
    | jq -r --arg branch "$release_branch" '
        to_entries[]
        | select(.key == $branch or (.key | startswith($branch + ".")))
        | .key'
)"

if [ -z "$branch_versions" ]; then
  echo "::error::${release_branch} 系のリリース情報を取得できませんでした" >&2
  exit 1
fi

latest_in_branch="$(printf '%s\n' "$branch_versions" | sort -V | tail -n 1)"

# 現行が最新patchなら何もしない（大半の日はここで終わる）
if [ "$latest_in_branch" = "$current_version" ]; then
  echo "${release_branch} 系の最新patchは ${current_version} で、更新はありません"
  wp_core_emit "current_version=${current_version}"
  wp_core_emit 'target_version='
  exit 0
fi

# 現行より新しいことを確認する。ダウングレードは自動でやってよい変更ではない
if [ "$(printf '%s\n%s\n' "$current_version" "$latest_in_branch" | sort -V | tail -n 1)" != "$latest_in_branch" ]; then
  echo "::error::現行 ${current_version} より新しいpatchが見つかりません（算出結果: ${latest_in_branch}）" >&2
  exit 1
fi

# 系列内の最大patchであれば通常 insecure にはならない。ここで落ちるのは wp.org 側の
# 情報がこちらの想定と食い違っているときなので、更新を作らず止める（fail-closed）
target_status="$(printf '%s' "$stable_check" | jq -r --arg v "$latest_in_branch" '.[$v] // empty')"
if [ "$target_status" = 'insecure' ]; then
  echo "::error::対象版 ${latest_in_branch} が insecure と判定されているため中止します" >&2
  exit 1
fi

echo "${current_version} → ${latest_in_branch} への更新が対象です (status=${target_status})"
wp_core_emit "current_version=${current_version}"
wp_core_emit "target_version=${latest_in_branch}"
