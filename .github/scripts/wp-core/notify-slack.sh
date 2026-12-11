#!/usr/bin/env bash
# Slackへ通知する。
#
# 通知が飛ばないまま静かに処理が進むと、見送りや失敗に誰も気付けなくなる。
# webhookが未設定でも不達でも、内容とその理由が必ずジョブログに残るようにしている。
# 呼び出し元を巻き込んで落とさないため、このスクリプトは常に成功で終わる。
#
# 使い方: SLACK_WEBHOOK_URL=... notify-slack.sh "1行目" "2行目" ...
set -uo pipefail

printf '%s\n' "$@"

if [ -z "${SLACK_WEBHOOK_URL:-}" ]; then
  echo "::warning::SLACK_WEBHOOK_URL が未設定のためSlack通知を送信できません"
  exit 0
fi

# PRタイトル等に含まれる引用符でJSONが壊れないよう jq に組み立てさせる
payload="$(printf '%s\n' "$@" | jq -Rs '{ text: . }')"

# --max-time を付けないとSlack側が応答しないときにジョブのタイムアウトまで待ち続ける
curl -sf --max-time 15 -X POST \
  -H 'Content-Type: application/json' \
  -d "$payload" \
  "$SLACK_WEBHOOK_URL" \
  || echo "::warning::Slack通知の送信に失敗しました"

exit 0
