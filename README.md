# 📈 Daily FICC News Bot

> 국내 채권·금리파생·환율(FICC)과 증시의 마감 데이터를 매 영업일 수집하고, **각 지표가 왜 그렇게
> 움직였는지**를 뉴스에서 찾아 정리한 뒤 텔레그램으로 보내는 자동화 프로젝트입니다.

매 영업일 19시, 아래 7개 섹션으로 구성된 메시지 한 통이 도착합니다.

| 섹션 | 내용 |
|:--|:--|
| 🗞️ 표지 | 날짜, 그날 시장을 관통하는 헤드라인, 2~3줄 요약 |
| 📊 오늘의 숫자 | 국고채 만기별 금리, 국채선물, USD/KRW, KOSPI를 고정폭 표로 정렬 |
| 📉 채권 | 만기별 금리와 선물 수치, 원인 분석 |
| 🔁 금리파생 | IRS와 본드스왑 레벨, 상품별 코멘트 |
| 💱 환율 | 최근 3개 영업일 종가 추이, 변동 원인, 향후 주목할 요인 |
| 📈 증시 | 코스피·코스닥 지수와 등락률, 투자자별 수급 기반 원인 분석 |
| 🗓️ 마무리 | 다음 영업일 일정이나 주간 체크리스트 |

<img width="280" height="609" alt="IMG_2955_compressed (1)" src="https://github.com/user-attachments/assets/3394128f-27ef-4204-91c8-990c9ac56926" />

---

## 🚀 설정 방법

### 1️⃣ 스킬 설치

Claude Code의 스킬 디렉터리로 클론하면 `/Daily_FICC_News_Bot` 명령으로 호출할 수 있습니다.
**디렉터리 이름이 스킬 이름이 되므로 그대로 맞춰야 합니다.**

```bash
git clone https://github.com/hyerae53/daily-ficc-news-bot \
  ~/.claude/skills/Daily_FICC_News_Bot
```

### 2️⃣ 텔레그램 봇 준비

1. 텔레그램에서 `@BotFather`에게 `/newbot`을 보내 봇을 만들고 토큰을 받습니다.
2. **만든 봇과 대화를 열어 아무 메시지나 한 번 보냅니다.** 이 과정을 거치지 않으면 채팅 ID를
   조회할 수 없습니다.

### 3️⃣ 시크릿 저장

```bash
python scripts/send_telegram.py --setup --token <BOT_TOKEN>
```

`getUpdates`로 채팅 ID를 찾아 `state/telegram.json`에 저장하고 연결 확인 메시지를 전송합니다.
`state/`는 `.gitignore`로 제외되어 있으므로 시크릿이 저장소에 올라가지 않습니다.

### 4️⃣ 실행 환경

로컬 경로는 모두 환경변수로 재정의할 수 있습니다. 설정하지 않으면 스크립트가 자신의 위치를
기준으로 경로를 계산합니다.

| 환경변수 | 기본값 | 용도 |
|:--|:--|:--|
| `FICC_PYTHON` | PATH에서 탐색 | 전송에 사용할 파이썬 실행 파일 |
| `FICC_OUT_ROOT` | `%USERPROFILE%\ficc` | 생성된 요약과 로그를 저장할 위치 |

> ⚠️ Windows에서 PATH의 `python`이 Microsoft Store 스텁이면 아무 동작도 하지 않고 종료 코드
> 9009를 반환합니다. 이 경우 `FICC_PYTHON`에 실제 파이썬 실행 파일의 절대경로를 지정하세요.

---

## ▶️ 실행 방법

| 상황 | 방법 |
|:--|:--|
| 대화형 세션에서 직접 실행 | Claude Code에서 `/Daily_FICC_News_Bot` 입력 |
| 특정 날짜를 다시 생성 | `daily_ficc.ps1 -TargetDate YYYY-MM-DD` |
| 이미 만든 메시지를 재전송 | `python scripts/send_telegram.py <메시지 파일>` |
| 휴대폰에서 요청 | `references/app-prompt.md`의 프롬프트를 Claude 앱에 붙여넣기 |

---

## 📂 저장소 구성

```
.
├── README.md
├── SKILL.md                   에이전트 작업 지침서 (0~5단계)
├── references/
│   ├── data-sources.md        지표별 출처, 수집 방법, 전일대비 계산 규칙
│   ├── content-style.md       문체와 톤, 섹션별 가이드, 텔레그램 포맷 규칙
│   └── app-prompt.md          휴대폰 Claude 앱에서 쓰는 자체완결 프롬프트
├── scripts/
│   ├── daily_ficc.ps1         로컬 자동 실행 러너 (Windows 작업 스케줄러용)
│   └── send_telegram.py       텔레그램 전송 헬퍼
└── state/                     시크릿과 캐시 (저장소에서 제외)
```
