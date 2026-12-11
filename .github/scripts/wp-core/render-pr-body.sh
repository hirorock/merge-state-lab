#!/usr/bin/env bash
# 更新PRの本文を組み立てる。
#
# ワークフローの run ブロック内でヒアドキュメントを書くとYAMLのインデントが本文に
# 混入してしまうため、本文はスクリプト側で組み立てる。
# PRの標準的な見出し構成（概要・やったこと・影響範囲など）に合わせている。
#
# 使い方: render-pr-body.sh <現行バージョン> <対象バージョン> <db_version_changed>
set -euo pipefail

current_version="${1:?現行バージョンを指定してください}"
target_version="${2:?対象バージョンを指定してください}"
db_version_changed="${3:?db_version_changedを指定してください}"

if [ "$db_version_changed" = 'true' ]; then
  db_note='あり（デプロイ時に `wp core update-db` を実行する想定）'
else
  db_note='なし'
fi

cat <<EOS
## 概要

* WordPress本体を ${current_version} から ${target_version} へ更新する

<!-- WP core patch update ワークフローによる自動生成PR -->

## やったこと

* [x] 公式のja版配布物 \`wordpress-${target_version}.zip\` で本体を差し替えた
* [x] checksums API との全ファイル照合に通過することを確認した

## やらなかったこと

* \`wp-content/plugins\`（akismet / hello.php）と \`wp-content/themes\`（twenty*）の更新
  * コア同梱物ではあるが本体ではなく、従来のコア更新でも対象外にしているため
* \`wp-config.php\` の変更
  * 公式配布物に含まれないため、この仕組みからは構造的に触れない

## 影響範囲

* ユーザーに影響すること
  * WordPress本体のpatch更新がマージ先に反映される
* 開発チームに影響すること
  * 無し
* システムに影響すること
  * DBスキーマ版の変化: ${db_note}

## 動作確認

* [x] 公式配布物との全ファイル照合（自動マージの直前にも再検証されます）

<!-- Develop・Staging環境では確認しない。本体の差し替え内容は公式配布物と
     1バイトも違わないことを機械的に保証しているため -->

## その他・備考

* 自動マージの対象は、次をすべて満たす場合のみです
  * 作成者と全commitがこのPRの作成者と同一であること
  * 変更ファイルが本体の対象パスだけであること
  * 公式配布物との全ファイル照合に通過すること
  * 競合しておらず、変更が要求されていないこと
* **このPRのマージを止めるには Draft にしてください**（新しい版が出ると閉じられ、新しいPRに置き換わります）
* 更新自体を止めるには Actions で \`WP core patch update\` を disable にしてください
* 問題が起きた場合は master の該当コミット（rebaseマージのためmergeコミットではない）を \`git revert\` して再デプロイしてください
EOS
