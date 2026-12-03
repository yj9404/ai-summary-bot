# 운영 가이드

## 1. 구성 요소와 설정값 위치

| 구성 요소 | 위치 | 비고 |
|---|---|---|
| 실행 트리거 | Google Cloud Scheduler 잡 `slack-summary-daily` (리전 `asia-northeast3`) | 매일 08:20 `Asia/Seoul` |
| 실행 환경 | GitHub Actions `Slack Summary` 워크플로 | `workflow_dispatch` 전용 |
| 요약 모델 | Vertex AI `gemini-3.6-flash` (`ai-bot.py`의 `summarize_messages`) | 위치는 `GCP_LOCATION` 환경변수, 기본값 `global` |
| Slack 앱 | Bot Token Scopes: `channels:history`(비공개 채널이면 `groups:history`), `chat:write` | 봇이 대상 채널에 초대되어 있어야 함 |

### GitHub Secrets (Settings → Secrets and variables → Actions)

| 이름 | 내용 |
|---|---|
| `SLACK_BOT_TOKEN` | Slack 앱의 Bot User OAuth Token (`xoxb-...`) |
| `SLACK_CHANNEL_ID` | 알림을 읽고 요약을 게시할 채널 ID |
| `GCP_CREDENTIALS` | Vertex AI 사용 권한(`roles/aiplatform.user`)이 있는 서비스 계정 키 JSON 전체. `project_id`도 여기서 읽음 |

### 코드에 고정된 값

- `ai-bot.py`의 `U092ANCTSKU`: 요약 대상에서 제외할 Slack 사용자 ID(요약 봇 자신). Slack 앱을 새로 만들면 새 봇의 사용자 ID로 바꿔야 함.
- 요약 프롬프트(`system_instruction`): 기관별 오류 집계 형식. 알림 포맷이 바뀌면 함께 수정.
- 메시지 본문 추출: `block_id == "contents"`인 블록만 사용(`extract_message_text`). 알림 발신 측 블록 구조가 바뀌면 요약이 비게 됨.

## 2. 스케줄러 설정 (최초 1회 / 토큰 교체 시)

### 2-1. GitHub 토큰 발급

GitHub → Settings → Developer settings → Personal access tokens → **Fine-grained tokens** → Generate new token

- Repository access: **Only select repositories** → 이 레포만 선택
- Permissions → Repository permissions → **Actions: Read and write** (이 외 권한은 주지 않음)
- Expiration: 조직 정책이 허용하는 최대 기간. **만료일을 캘린더에 등록해 둘 것** (만료되면 요약이 조용히 멈춤)

### 2-2. Cloud Scheduler 잡 생성

> **Windows는 Git Bash에서 실행한다.** 이 문서의 모든 명령은 bash 기준이다.

사전 준비: Google Cloud CLI 설치 후 `gcloud auth login`으로 로그인.

```bash
curl https://sdk.cloud.google.com > install.sh
bash install.sh
# 설치 중 PATH 수정 질문에 Y. 새 터미널에서 gcloud가 안 잡히면:
echo 'export PATH="$HOME/google-cloud-sdk/bin:$PATH"' >> ~/.bashrc
```

```bash
export GCP_PROJECT_ID=<Vertex AI를 쓰는 프로젝트 ID>
export GITHUB_REPO=<owner>/ai-summary-bot
read -rs -p "GitHub token: " GITHUB_DISPATCH_TOKEN && export GITHUB_DISPATCH_TOKEN && echo
bash scripts/setup-scheduler.sh

# 바로 한 번 실행해서 확인
gcloud scheduler jobs run slack-summary-daily --location=asia-northeast3 --project=$GCP_PROJECT_ID

unset GITHUB_DISPATCH_TOKEN
```

GitHub Actions 탭에 `workflow_dispatch` 이벤트로 실행이 생기면 정상이다.
같은 스크립트를 다시 실행하면 기존 잡을 갱신하므로 토큰 교체도 같은 방법으로 한다.

### 비용

Cloud Scheduler는 **결제 계정당 잡 3개까지 무료**이고, 넘으면 잡당 월 $0.10이다.
이 봇은 잡 1개만 쓴다. 같은 결제 계정에 이미 잡이 3개 이상 있다면 아래 대안을 쓴다.
GitHub Actions는 공개 레포면 무료이고, 비공개 레포도 무료 제공량(월 2,000분) 안에서 충분하다(1회 약 1~2분).

### 대안: cron-job.org (GCP를 쓸 수 없을 때)

무료 외부 크론 서비스로도 똑같이 설정할 수 있다. Job을 하나 만들고 아래처럼 넣는다.

- URL: `https://api.github.com/repos/<owner>/ai-summary-bot/actions/workflows/slack-summary.yml/dispatches`
- Schedule: 매일 08:20, Timezone `Asia/Seoul`
- Method: `POST`, Body: `{"ref":"main"}`
- Headers: `Accept: application/vnd.github+json`, `Authorization: Bearer <토큰>`, `X-GitHub-Api-Version: 2022-11-28`

개인 계정에 묶이므로, 조직 GCP 프로젝트의 Cloud Scheduler를 우선 사용한다.

## 3. 일상 운영

### 특정 날짜 다시 요약하기 (누락·실패 시)

GitHub → Actions → **Slack Summary** → **Run workflow** → `target_date`에 `YYYY-MM-DD`(KST) 입력 후 실행.
비워 두면 실행 시점 기준 어제를 요약한다.

[GitHub CLI](https://cli.github.com/)(`gh auth login` 필요)로도 실행할 수 있다:

```bash
gh workflow run slack-summary.yml -f target_date=2026-12-01

# 실행 결과 확인
gh run list --workflow=slack-summary.yml --limit 5
```

### 실행 이력 확인

- 트리거 쪽: GCP 콘솔 → Cloud Scheduler → `slack-summary-daily` → 마지막 실행 결과
- 실행 쪽: GitHub → Actions → Slack Summary. 로그에 `요약 대상 날짜: YYYY-MM-DD`가 찍힌다.

## 4. 장애 대응

| 증상 | 확인할 것 |
|---|---|
| 아침에 요약이 안 올라옴 | ① Cloud Scheduler 마지막 실행 상태 → `401/403`이면 GitHub 토큰 만료·권한 문제(2-1 재발급 후 2-2 재실행) ② Actions에 실행이 생겼는데 실패면 로그 확인 |
| Actions 로그에 `not_in_channel` / `missing_scope` | 봇이 채널에 초대됐는지, Slack 앱 스코프 확인 |
| Actions 로그에 Vertex AI 권한·모델 오류 | `GCP_CREDENTIALS` 서비스 계정 권한, 모델명(`gemini-3.6-flash`) 지원 종료 여부 |
| "해당 일자에는 알림 메시지가 없습니다."만 계속 나옴 | 실제로 알림이 없었는지, 알림 블록 구조(`block_id == "contents"`) 변경 여부 |
| 요약이 두 번 올라옴 | 같은 날 수동 실행과 스케줄 실행이 겹쳤는지 확인 |

## 5. 소유 계정·권한 변경 시 체크리스트

현재 운영에 필요한 권한이 특정 개인 계정에 묶인 항목들이다. 소유자가 바뀌면 순서대로 옮긴다.

- [ ] **GitHub 레포**: 조직 레포로 이전(Settings → Transfer)하거나 새 관리자에게 Admin 권한 부여
- [ ] **GitHub 토큰**: 새 관리자 계정으로 2-1 재발급 → 2-2 스크립트 재실행 → 기존 토큰 삭제
  (레포를 이전하면 `GITHUB_REPO` 값도 바뀌므로 반드시 재실행)
- [ ] **GitHub Secrets**: 값은 조회가 불가하므로, 원본(Slack 앱 설정 화면, GCP 서비스 계정)의 위치를 새 관리자에게 공유
- [ ] **Slack 앱**: 새 관리자를 앱 Collaborator로 추가 (api.slack.com/apps → 앱 → Collaborators)
- [ ] **GCP 프로젝트**: 새 관리자에게 Cloud Scheduler 관리(`roles/cloudscheduler.admin`) 및 서비스 계정 키 관리 권한 부여
- [ ] **만료 일정**: GitHub 토큰 만료일, 서비스 계정 키 교체 주기를 새 관리자 캘린더에 등록
