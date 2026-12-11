#!/usr/bin/env bash
# WordPress本体を公式配布物で差し替える。
#
# 触るのは lib.sh が定義する対象パスだけで、wp-content/plugins・wp-content/themes・
# wp-config.php には一切触れない。
#
# 使い方: apply-core-update.sh <対象バージョン> <現行バージョン>
#
# 出力（$GITHUB_OUTPUT、無ければ標準出力）:
#   db_version_changed=true|false
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=./lib.sh
source "${script_dir}/lib.sh"

target_version="${1:?対象バージョンを指定してください}"
current_version="${2:?現行バージョンを指定してください}"

repo_root="$(pwd)"
work_dir="$(mktemp -d)"
trap 'rm -rf "$work_dir"' EXIT

# --- 1. 公式のja版zipを取得して展開する ---
archive="${work_dir}/wordpress.zip"
download_url="${WP_CORE_DOWNLOAD_BASE}/${WP_CORE_LOCALE}/wordpress-${target_version}.zip"

echo "公式配布物を取得します: ${download_url}"
curl -fsSL --max-time 300 -o "$archive" "$download_url"
unzip -q "$archive" -d "$work_dir"

source_dir="${work_dir}/wordpress"
if [ ! -d "${source_dir}/wp-includes" ]; then
  echo "::error::展開した配布物に wp-includes がありません: ${source_dir}" >&2
  exit 1
fi

# --- 2. 展開したものが公式のmd5と一致することを確認する ---
# 差し替えてから壊れていたと分かるより、差し替える前に落とすほうがよい
"${script_dir}/verify-core-checksums.sh" "$target_version" "$source_dir"

# --- 3. 対象パスの一覧を作る ---
new_checksums="${work_dir}/new.tsv"
old_checksums="${work_dir}/old.tsv"
wp_core_fetch_checksums "$target_version" > "$new_checksums"

# 旧版の一覧は「コアから削除されたファイル」を割り出すために要る。
# 取得できないまま進めると消し忘れが残るので、その場合は中止する（fail-closed）
if ! wp_core_fetch_checksums "$current_version" > "$old_checksums"; then
  echo "::error::現行バージョン ${current_version} のchecksumsを取得できませんでした" >&2
  exit 1
fi

new_paths="${work_dir}/new-paths.txt"
old_paths="${work_dir}/old-paths.txt"
wp_core_paths_outside_replaced_dirs < "$new_checksums" | LC_ALL=C sort > "$new_paths"
wp_core_paths_outside_replaced_dirs < "$old_checksums" | LC_ALL=C sort > "$old_paths"

# --- 4. wp-admin と wp-includes はディレクトリごと差し替える ---
# コア側で削除されたファイルを確実に消すため、上書きではなく作り直す。
# この2ディレクトリにリポジトリ独自のファイルが1件も無いことは検証スクリプトが担保している
echo "wp-admin / wp-includes を差し替えます"
rm -rf "${repo_root}/wp-admin" "${repo_root}/wp-includes"
cp -a "${source_dir}/wp-admin" "${source_dir}/wp-includes" "${repo_root}/"

# --- 5. ルートファイルと wp-content/languages は上書きコピーする ---
# wp-content/languages にはコア同梱ではないプラグイン・テーマの翻訳が同居しているため、
# ディレクトリごと作り直してはいけない
removed="${work_dir}/removed.txt"
LC_ALL=C comm -23 "$old_paths" "$new_paths" > "$removed"
if [ -s "$removed" ]; then
  echo "コアから削除されたファイルを取り除きます:"
  cat "$removed"
  (cd "$repo_root" && tr '\n' '\0' < "$removed" | xargs -0 --no-run-if-empty rm -f)
fi

echo "ルートファイルと wp-content/languages を更新します（$(wc -l < "$new_paths")ファイル）"
(cd "$source_dir" && tr '\n' '\0' < "$new_paths" \
  | xargs -0 --no-run-if-empty cp -a --parents -t "$repo_root")

# --- 6. コミット対象のパス一覧を書き出す ---
# git add に渡すパスをこちらで確定させておく。sparse-checkout環境で `git add -A` に
# 広いパスを渡すと、チェックアウトされていない wp-content/plugins などの扱いが
# gitの内部挙動任せになるため、触ったパスだけを明示的に列挙する
if [ -n "${WP_CORE_STAGE_LIST:-}" ]; then
  {
    printf '%s\n' 'wp-admin' 'wp-includes'
    cat "$new_paths"
    cat "$removed"
  } | LC_ALL=C sort -u > "$WP_CORE_STAGE_LIST"
fi

# --- 7. 差し替え後の作業ツリーを検証する ---
"${script_dir}/verify-core-checksums.sh" "$target_version" "$repo_root"

# --- 8. DBスキーマの版が変わったかを伝える ---
# 変わっていてもデプロイ時に wp core update-db を実行する運用のため
# 自動マージは止めないが、PR本文とSlack通知に載せて分かるようにする
previous_db_version="$(git -C "$repo_root" show "HEAD:wp-includes/version.php" \
  | wp_core_read_version_var /dev/stdin wp_db_version)"
db_version="$(wp_core_read_version_var "${repo_root}/wp-includes/version.php" wp_db_version)"

if [ "$previous_db_version" != "$db_version" ]; then
  echo "DBスキーマの版が変わりました: ${previous_db_version} → ${db_version}"
  wp_core_emit 'db_version_changed=true'
else
  wp_core_emit 'db_version_changed=false'
fi
