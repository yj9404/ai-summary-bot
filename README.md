# ai-summary-bot

Slack 알림 채널에 쌓인 전일자 오류 알림을 Gemini(Vertex AI)로 요약해 같은 채널에 매일 아침 게시하는 봇.

## 동작 흐름

```
Google Cloud Scheduler (매일 KST 08:20)
  └─ POST GitHub API: workflow_dispatch
       └─ GitHub Actions: .github/workflows/slack-summary.yml
            └─ python ai-bot.py
                 1. 대상 날짜 결정 (TARGET_DATE 또는 실행 시점 기준 어제, KST)
                 2. Slack conversations.history로 해당 날짜(00:00~24:00 KST) 메시지 수집
                 3. Vertex AI Gemini로 요약
                 4. 같은 채널에 요약 게시
```

GitHub Actions의 `schedule` 트리거는 부하에 따라 수 시간 지연되거나 누락되기 때문에 쓰지 않는다.
외부 스케줄러가 정시에 `workflow_dispatch`를 호출하는 방식으로 실행 시각을 보장한다.

## 파일 구성

| 경로 | 역할 |
|---|---|
| `ai-bot.py` | 본체. 메시지 수집 → 요약 → 게시 |
| `.github/workflows/slack-summary.yml` | 실행 환경 정의. 수동 실행 시 `target_date` 입력 가능 |
| `scripts/setup-scheduler.sh` | Cloud Scheduler 잡 생성/갱신 스크립트 |
| `test_ai_bot.py` | 단위 테스트 (외부 의존성은 mock 처리) |
| `benchmark.py` | 페이지네이션 성능 측정용 스크립트 |
| `docs/OPERATIONS.md` | 운영 가이드: 설정값, 재실행, 토큰 갱신, 장애 대응 |

## 로컬 실행

> Windows는 Git Bash에서 실행한다. 이 레포의 모든 명령은 bash 기준이다.

```bash
pip install -r requirements.txt

export SLACK_BOT_TOKEN=xoxb-...
export SLACK_CHANNEL_ID=C...
export GOOGLE_APPLICATION_CREDENTIALS=/path/to/gcp-key.json
export TARGET_DATE=2026-12-01   # 선택. 생략 시 어제(KST)

python ai-bot.py
```

> 로컬 실행도 실제 채널에 게시된다. 테스트 목적이면 별도 테스트 채널 ID를 사용할 것.

## 테스트

```bash
python -m unittest test_ai_bot -v
```

운영 관련 상세 내용은 [docs/OPERATIONS.md](docs/OPERATIONS.md) 참고.
