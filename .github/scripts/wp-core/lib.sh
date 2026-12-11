#!/usr/bin/env bash
# WordPress本体のpatch自動アップデートで共通に使う処理。
#
# 「どのファイルが自動更新の対象か」の定義は、更新を作る側（apply-core-update.sh）と
# 検証する側（verify-core-checksums.sh）が必ず同じものを見ていなければ意味がない。
# 同一概念の重複なのでここに一箇所だけ置く。
#
# このファイルは単体では実行せず、source して使う。

# 本体は ja 版を使う（wp-includes/version.php の $wp_local_package が 'ja'）。
# ja 版のzipには wp-content/languages の翻訳ファイルが同梱されている
readonly WP_CORE_LOCALE='ja'

readonly WP_CORE_STABLE_CHECK_URL='https://api.wordpress.org/core/stable-check/1.0/'
readonly WP_CORE_CHECKSUMS_URL='https://api.wordpress.org/core/checksums/1.0/'
readonly WP_CORE_DOWNLOAD_BASE='https://downloads.wordpress.org/release'

# wp.org APIの応答待ちでジョブのタイムアウトまで張り付かないようにする
readonly WP_CORE_CURL_TIMEOUT=60

# 公式checksumsのうち自動更新の対象とするエントリを「パス<TAB>md5」で出力する。
#
# 除外するのは wp-content/plugins（akismet / hello.php）と wp-content/themes（twenty*）。
# これらは同梱物ではあるがコア本体ではなく、過去のコア更新コミットでも一度も更新して
# いない。ここで対象に含めると、これまでの運用と無関係に数百ファイルの差分が毎回混ざる。
#
# 結果として対象になるのは次の4つ。
#   - リポジトリルートの16ファイル（wp-settings.php / index.php / readme.html など）
#   - wp-admin/**
#   - wp-includes/**
#   - wp-content/index.php と wp-content/languages/**
#
# wp-config.php は公式配布物に含まれない（あるのは wp-config-sample.php だけ）ため、
# この仕組みからは構造的に触れない
wp_core_fetch_checksums() {
  local version="$1"

  curl -fsS --max-time "$WP_CORE_CURL_TIMEOUT" \
    "${WP_CORE_CHECKSUMS_URL}?version=${version}&locale=${WP_CORE_LOCALE}" \
    | jq -r --arg version "$version" '
        .checksums as $raw
        | (if ($raw | type) == "object" and ($raw | has($version))
              and (($raw[$version] | type) == "object")
           then $raw[$version]
           else $raw
           end) as $files
        | if ($files | type) != "object" or ($files | length) == 0 then
            error("checksums APIの応答を解釈できません")
          else
            $files
          end
        | to_entries[]
        | select(.key | (startswith("wp-content/plugins/") or startswith("wp-content/themes/")) | not)
        | [.key, .value]
        | @tsv'
}

# 対象パスのうち wp-admin/ と wp-includes/ に属さないものを出力する。
# この2ディレクトリはディレクトリごと差し替えるため、1ファイルずつ扱う処理からは外す
wp_core_paths_outside_replaced_dirs() {
  awk -F'\t' '$1 !~ /^wp-(admin|includes)\// { print $1 }'
}

# wp-includes/version.php から変数の値を読む。
# 正規表現で拾うのは、WP本体のPHPをこの用途のためだけに読み込むのは大げさなため
wp_core_read_version_var() {
  local file="$1"
  local name="$2"

  awk -F"'" -v name="\$${name} = " '
    index($0, name) == 1 {
      if (NF >= 2) { print $2; exit }        # 文字列リテラル（$wp_version）
      gsub(/[^0-9]/, "", $0); print $0; exit # 数値リテラル（$wp_db_version）
    }' "$file"
}

# 出力先。GitHub Actions上では $GITHUB_OUTPUT、ローカル実行では標準出力
wp_core_emit() {
  printf '%s\n' "$1" >> "${GITHUB_OUTPUT:-/dev/stdout}"
}
