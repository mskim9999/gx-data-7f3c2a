# DB·API 구성

화면(GitHub Pages)은 그대로 두고, 같은 데이터를 Supabase(무료 요금제) Postgres에 넣어
읽기 전용 API로 조회하게 하는 구성입니다. 설정을 넣기 전까지는 예전처럼 `data.json`으로 돕니다.

## 흐름

1. PC 수집 스크립트가 `data.json`·`etf.json`을 만들어 main에 올립니다(지금과 같음).
2. GitHub Actions `DB 적재`가 `db/build_rows.py`로 화면과 같은 계산값(PER·ROE 등)을 미리 만들고,
   `db/schema.sql`로 표 구조를 맞춘 뒤 `db/load.sql`로 한 번에 바꿔 넣습니다(적재 중에도 이전 데이터가 보임).
3. 화면(`index.html`)은 `api-config.js`에 주소와 공개 키가 있으면 조건에 맞는 50줄만 API에서 받습니다.
   API가 응답하지 않으면 자동으로 `data.json`으로 돌아갑니다. 주소 끝에 `?json=1`을 붙이면 비교용으로 `data.json`만 씁니다.

4. ETF 화면(`etf.html`)도 같은 설정을 봅니다. ETF는 4천여 줄이라 `etfs` 표와 `meta`의 `etf` 값을 전부 받아 화면에서 거르고 정렬합니다
   (DB에 계산 열을 따로 두지 않아, 필터를 바꿔도 DB 쪽은 손대지 않습니다). 실패하면 `etf.json`으로 돌아가고, `?json=1`도 같게 동작합니다.

## 표

| 표 | 내용 |
|---|---|
| `companies` | 기업 1줄씩. 정렬·필터용 계산 열(업종(대) 포함)과 화면용 원본 행(`r`) |
| `company_daily` | 날짜별 주가·시가총액·PER·PBR 기록(180일 보관) |
| `etfs` | ETF 목록 |
| `meta` | 기준일·환율 등 |

익명 사용자는 조회만 할 수 있습니다(RLS). 쓰기는 적재용 DB 계정만 합니다.

## 처음 한 번 설정

1. supabase.com에서 무료 프로젝트를 만듭니다.
2. 프로젝트의 **Connect** 화면에서 **Session pooler** 연결 문자열(비밀번호 포함)을 복사해
   이 저장소 **Settings > Secrets and variables > Actions**에 `SUPABASE_DB_URL`로 넣습니다.
   이 값은 쓰기 권한이 있으니 화면 코드나 채팅에 붙여 넣지 않습니다.
3. 이 구성을 main에 합칩니다. 합치면 `DB 적재`가 자동으로 한 번 돕니다.
   (Actions의 **Run workflow** 버튼은 작업 파일이 main에 있어야 나타나므로, 합치기 전에는 쓸 수 없습니다.)
4. 적재가 끝나면 프로젝트 **Settings > API**의 Project URL과 공개 키(publishable 또는 anon)를 `api-config.js`에 넣습니다.
   `service_role`·secret 키는 절대 넣지 않습니다. 이때부터 화면이 DB에서 데이터를 받습니다.

## 화면 필터를 바꿀 때

필터·정렬·열을 `index.html`에 더하면 DB 쪽도 함께 바꿔야 결과가 같습니다.
계산 열은 `db/build_rows.py`와 `db/schema.sql`, 조회 조건은 `index.html`의 'DB·API 모드' 부분(`SK`, `apiFilters`)입니다.
DB를 이미 만든 뒤 열을 더할 때는 `schema.sql`에 `alter table ... add column if not exists`도 넣어야 합니다.
