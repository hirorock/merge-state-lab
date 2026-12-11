#!/usr/bin/env bash
# Node.jsの自動更新の対象バージョンを解決する。
#
# 対象は「.node-version と同じメジャーのLTSの最新版」。Node.jsは旧minorにpatchを出さないため
# minorは固定しない。メジャーの更新は動作確認が要るため人が行う。
#
# 出力（$GITHUB_OUTPUT、無ければ標準出力）。更新が無ければ $GITHUB_OUTPUT には何も書かない:
#   current_version=24.22.1
#   target_version=24.23.0
set -euo pipefail

readonly VERSION_FILE='.node-version'
readonly NODE_DIST_INDEX_URL='https://nodejs.org/dist/index.json'
# nodejs.org の応答待ちで張り付かないようにする
readonly NODE_CURL_TIMEOUT=60

current_version="$(tr -d '[:space:]' < "$VERSION_FILE")"
current_version="${current_version#v}"
# 24 や lts/* では比較できないため、完全な版だけを受け付ける
if ! [[ "$current_version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "::error::${VERSION_FILE} の値を解釈できません: ${current_version}" >&2
  exit 1
fi
major="${current_version%%.*}"

index_json="$(curl -fsS --max-time "$NODE_CURL_TIMEOUT" "$NODE_DIST_INDEX_URL")"

# 同じメジャーのLTS版を抜き出す。末尾のドットで 2系が 24系を拾わないようにする
major_versions="$(
  printf '%s' "$index_json" \
    | jq -r --arg prefix "v${major}." '
        .[]
        | select((.version | startswith($prefix)) and .lts != false)
        | .version | ltrimstr("v")'
)"

if [ -z "$major_versions" ]; then
  # LTS化前のメジャーの採用は想定内。失敗にすると毎晩通知が飛ぶため、更新なしとする
  if printf '%s' "$index_json" \
    | jq -e --arg prefix "v${major}." 'any(.[]; .version | startswith($prefix))' > /dev/null; then
    echo "::warning::${major} 系はまだLTSではないため、自動更新の対象外です"
    exit 0
  fi
  echo "::error::${major} 系のリリース情報を取得できませんでした" >&2
  exit 1
fi

latest_in_major="$(printf '%s\n' "$major_versions" | sort -V | tail -n 1)"

# 大半の日はここで終わる
if [ "$latest_in_major" = "$current_version" ]; then
  echo "${major} 系の最新は ${current_version} で、更新はありません"
  exit 0
fi

# ダウングレードはしない
if [ "$(printf '%s\n%s\n' "$current_version" "$latest_in_major" | sort -V | tail -n 1)" != "$latest_in_major" ]; then
  echo "::error::現行 ${current_version} より新しい版が見つかりません（算出結果: ${latest_in_major}）" >&2
  exit 1
fi

echo "${current_version} → ${latest_in_major} への更新が対象です"
printf '%s\n' "current_version=${current_version}" "target_version=${latest_in_major}" \
  >> "${GITHUB_OUTPUT:-/dev/stdout}"
