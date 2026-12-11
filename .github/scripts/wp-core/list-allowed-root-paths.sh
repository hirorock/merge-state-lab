#!/usr/bin/env bash
# 自動更新が触ってよいパスのうち、ディレクトリで判定できないものを列挙する。
#
# wp-admin/ wp-includes/ wp-content/languages/ の3つは接頭辞で判定できるが、
# リポジトリルート直下のファイルと wp-content/index.php は個別に列挙するしかない。
# 一覧を公式配布物から引くことで、wp-config.php のような配布物に含まれないファイルは
# 構造的にこの一覧へ入らない。
#
# 使い方: list-allowed-root-paths.sh <バージョン>
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=./lib.sh
source "${script_dir}/lib.sh"

version="${1:?バージョンを指定してください}"

wp_core_fetch_checksums "$version" \
  | cut -f1 \
  | grep -vE '^(wp-admin|wp-includes|wp-content/languages)/'
