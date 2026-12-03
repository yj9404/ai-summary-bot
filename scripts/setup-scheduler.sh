#!/usr/bin/env bash
# Google Cloud Scheduler 잡을 생성(이미 있으면 갱신)한다.
# 매일 KST 08:20에 GitHub workflow_dispatch API를 호출해 Slack 요약 워크플로를 실행시킨다.
#
# 사용법 (자세한 내용은 docs/OPERATIONS.md):
#   export GCP_PROJECT_ID=<프로젝트 ID>
#   export GITHUB_REPO=<owner>/<repo>          # 예: my-org/ai-summary-bot
#   export GITHUB_DISPATCH_TOKEN=<fine-grained PAT, Actions: Read and write>
#   bash scripts/setup-scheduler.sh
#
# 토큰은 명령줄 인자가 아닌 환경변수로 받는다 (셸 히스토리에 남지 않게 하기 위함).
set -euo pipefail

: "${GCP_PROJECT_ID:?GCP_PROJECT_ID 환경변수가 필요합니다}"
: "${GITHUB_REPO:?GITHUB_REPO 환경변수가 필요합니다 (owner/repo)}"
: "${GITHUB_DISPATCH_TOKEN:?GITHUB_DISPATCH_TOKEN 환경변수가 필요합니다}"

JOB_NAME="${JOB_NAME:-slack-summary-daily}"
LOCATION="${LOCATION:-asia-northeast3}"        # 서울 리전
SCHEDULE="${SCHEDULE:-20 8 * * *}"             # time-zone 기준 (KST 08:20)
WORKFLOW_FILE="${WORKFLOW_FILE:-slack-summary.yml}"
GIT_REF="${GIT_REF:-main}"

URI="https://api.github.com/repos/${GITHUB_REPO}/actions/workflows/${WORKFLOW_FILE}/dispatches"
HEADERS="Accept=application/vnd.github+json,X-GitHub-Api-Version=2022-11-28,Content-Type=application/json,Authorization=Bearer ${GITHUB_DISPATCH_TOKEN}"
BODY="{\"ref\":\"${GIT_REF}\"}"

gcloud services enable cloudscheduler.googleapis.com --project="$GCP_PROJECT_ID"

if gcloud scheduler jobs describe "$JOB_NAME" --location="$LOCATION" --project="$GCP_PROJECT_ID" >/dev/null 2>&1; then
  ACTION=update
  HEADER_FLAG=--update-headers
else
  ACTION=create
  HEADER_FLAG=--headers
fi

gcloud scheduler jobs "$ACTION" http "$JOB_NAME" \
  --project="$GCP_PROJECT_ID" \
  --location="$LOCATION" \
  --schedule="$SCHEDULE" \
  --time-zone="Asia/Seoul" \
  --uri="$URI" \
  --http-method=POST \
  "$HEADER_FLAG"="$HEADERS" \
  --message-body="$BODY" \
  --max-retry-attempts=2 \
  --min-backoff=60s

echo "완료: ${JOB_NAME} (${ACTION}) — ${SCHEDULE} Asia/Seoul → ${GITHUB_REPO}@${GIT_REF}"
echo "즉시 테스트: gcloud scheduler jobs run ${JOB_NAME} --location=${LOCATION} --project=${GCP_PROJECT_ID}"
