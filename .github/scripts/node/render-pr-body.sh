#!/usr/bin/env bash
# 更新PRの本文を組み立てる。
#
# run ブロック内のヒアドキュメントはYAMLのインデントが混ざるため、スクリプトに分ける。
# 見出しはPRの標準的な構成（概要・やったこと・影響範囲など）に合わせる。
#
# 使い方: render-pr-body.sh <現行バージョン> <対象バージョン>
set -euo pipefail

current_version="${1:?現行バージョンを指定してください}"
target_version="${2:?対象バージョンを指定してください}"

cat <<EOS
## 概要

* \`.node-version\` を ${current_version} から ${target_version} へ更新する

<!-- Node.js patch update ワークフローによる自動生成PR -->

## やったこと

* [x] \`.node-version\` を ${target_version}（同じメジャーのLTSの最新版）に書き換えた
  * リリースノート: https://nodejs.org/en/blog/release/v${target_version}

## やらなかったこと

* メジャーの更新（動作確認が要るため人が行う）

## 影響範囲

* ユーザーに影響すること
  * 無し（マージでデプロイは走るが、成果物は変わらない）
* 開発チームに影響すること
  * 開発環境とCIの Node.js が ${target_version} になる
* システムに影響すること
  * 無し

## 動作確認

- npm build check（自動マージの前に成功を確認する）

## その他・備考

* 営業日11:30に自動マージする（変更が \`.node-version\` だけで、チェックがすべて成功した場合）
* **このPRを止めるには Draft にする**（新しい版が出ると閉じられ、新しいPRに置き換わる）。更新自体を止めるには \`Node.js patch update\` を disable にする
EOS
