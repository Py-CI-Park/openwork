# 폐쇄망 상세 설치·사용 매뉴얼 — OpenWork Den (셀프호스트 팀 플랫폼)

이 문서는 **폐쇄망 PC 운영자가 처음부터 끝까지 그대로 따라 하는** 단일 설치·사용 매뉴얼입니다.
OpenWork 의 셀프호스트 팀 플랫폼 **Den**(`den-api` + `den-web` + `inference` + MySQL)을 인터넷
접속 없이 폐쇄망 Windows PC 에 설치·운영하는 절차를 다룹니다.

이 문서는 `offline_package.bat` 이 만드는 오프라인 ZIP 안에 `docs\closed-network-den-install-manual.md`
로 함께 포함되어 반입됩니다. 배치 3종(`offline_package.bat` → `setup_offline.bat` →
`start_offline.bat`)은 자매 프로젝트 AeroOne 의 폐쇄망 설치 패턴을 그대로 따릅니다.

---

## 0. 한눈에 — 3개 서비스 / 1개 DB / 단일 조직 모드

| 서비스 | 접속 | 포트 | 인증 |
|---|---|---|---|
| Den Web | `http://<host>:3005/` | 3005 | Better Auth (이메일/비밀번호, 첫 관리자 자동 부트스트랩) |
| Den API | (Den Web 이 내부적으로 프록시) | 8790 | Better Auth 세션 / API 키 / MCP OAuth |
| Inference (선택) | (내부 프록시 전용) | 8791 | `INFERENCE_ADMIN_TOKEN` — **인터넷 egress 필요** (openrouter.ai), 완전 폐쇄망에서는 프록시 호출만 실패하고 나머지 기능은 정상 동작 |
| MySQL (포터블) | 127.0.0.1 전용, LAN 미노출 | 3306 | 자동 생성된 전용 계정(`openwork`), 자격증명은 `data\mysql\.credentials` |

이 배포는 `DEN_ORG_MODE=single_org` 로 동작합니다 — 조직 생성/전환 없이 설치된 PC 전체가 하나의
회사(조직) 전용 인스턴스로 동작하며, `--admin-email` 로 지정한 이메일이 첫 로그인 시 자동으로
소유자(owner) 로 부트스트랩됩니다. 자세한 배경은 `docs/single-org-mode-plan.md` 참고.

---

## 1. 인터넷 PC에서 반입물 모으기

USB 등 **단방향 허용 매체**로 폐쇄망 PC에 복사할 것:

1. **OpenWork Den 오프라인 ZIP** — 이 저장소(`closed-network-den` 브랜치 이상)의 루트에서:
   ```cmd
   offline_package.bat
   ```
   실행 → `dist\openwork-den-offline-<버전>-<스탬프>.zip` 생성.
   - pnpm workspace 를 빌드하고, `pnpm deploy --legacy --prod` 로 den-api/den-web/inference 를
     각각 **자기완결 node_modules** 로 패키징합니다 (pnpm 전역 스토어 심볼릭 링크에 의존하지
     않음 — 다른 PC로 복사해도 깨지지 않습니다. 참고: https://pnpm.io/cli/deploy).
   - `tools\den-db` 는 `--prod` 없이 배포되어 `drizzle-kit`/`tsx` 를 포함합니다 — 폐쇄망 PC 에서
     pnpm 없이도 마이그레이션을 실행하기 위함입니다.
2. **Node.js LTS 설치파일** (선택, 폐쇄망 PC 에 Node 가 없다면 필수) —
   `packaging\closed-network\offline_installers\` 에 미리 넣어두면 ZIP 안
   `offline_assets\installers\` 로 자동 동봉됩니다. https://nodejs.org/en/download
3. **MySQL 8.4 noinstall ZIP** (`mysql-8.4.x-winx64.zip`, 필수) — 같은 폴더에 미리 넣어두면
   자동 동봉됩니다. https://dev.mysql.com/downloads/mysql/ → "Windows (x86, 64-bit), ZIP Archive"
   선택.

> **폐쇄망 PC 런타임 전제**: Node.js LTS 가 설치되어 있어야 합니다(없으면 동봉된
> `offline_assets\installers\node-*.msi` 를 먼저 실행). MySQL 은 별도 설치가 필요 없습니다 —
> `setup_offline.bat` 이 동봉된 noinstall ZIP 을 그 자리에서 압축 해제·초기화합니다.

---

## 2. 폐쇄망 PC — 설치

```cmd
:: 공백·한글 없는 경로에 압축 해제. 예: D:\openwork-den\
cd D:\openwork-den
setup_offline.bat --admin-email=admin@yourcompany.internal
```

`setup_offline.bat` 이 자동으로 수행하는 일:

- 동봉된 MySQL noinstall ZIP 을 `mysql\` 에 압축 해제하고, `data\mysql\` 에 포터블 데이터
  디렉터리를 초기화합니다 (`mysqld --initialize-insecure`). 이미 초기화되어 있으면 재사용합니다.
- **최초 1회만**: MySQL 을 임시로 기동해 `openwork_den` 데이터베이스와 전용 계정을 생성한 뒤
  종료합니다. 생성된 자격증명은 `data\mysql\.credentials` 에 저장됩니다 — **이 파일은 절대
  커밋하거나 공유하지 마세요.**
- `ee\apps\den-api\.env`, `ee\apps\den-web\.env`, `ee\apps\inference\.env` 를 작성합니다
  (기존 파일이 있으면 `.env.bak` 으로 백업). LAN IPv4 를 자동 감지해 CORS/인증 origin 에
  반영하며, `--local` 로 이 PC 전용, `--allow-host=<IP>` 로 특정 IP 강제도 가능합니다.
  - **중요**: `BETTER_AUTH_SECRET` / `DEN_DB_ENCRYPTION_KEY` 는 재실행해도 **회전되지
    않습니다** — 이미 발급된 로그인 세션과 DB 암호화 컬럼을 무효화하지 않기 위함입니다
    (AeroOne 의 매번 새로 생성되는 `ADMIN_PASSWORD` 와는 다른 동작입니다).
- `tools\den-db` 에 동봉된 `drizzle-kit`/`tsx` 로 마이그레이션을 실행합니다 (재실행해도
  안전 — `__drizzle_migrations` 테이블로 이미 적용된 마이그레이션을 추적합니다).

`--admin-email` 을 지정하지 않았다면, `start_offline.bat` 실행 전에
`ee\apps\den-api\.env` 의 `DEN_SINGLE_ORG_OWNER_EMAILS` / `DEN_BOOTSTRAP_ADMIN_EMAILS` 를
직접 채워야 첫 관리자 계정이 자동 생성됩니다 (콤마로 여러 명 지정 가능).

전체 옵션: `setup_offline.bat --help`

---

## 3. 폐쇄망 PC — 기동 / 정지

```cmd
cd D:\openwork-den
start_offline.bat
```

- 포터블 MySQL → den-api → den-web → inference 순서로 각각 색이 다른 콘솔 창에 기동하고,
  헬스체크(`/health`, `/api/health`) 통과 후 브라우저를 엽니다.
- 열리는 URL은 `setup_offline.bat` 이 기록한 `ee\apps\den-web\.env` 의
  `DEN_WEB_PUBLIC_ORIGIN` 값을 그대로 사용합니다 — 설치 시 정한 LAN 모드와 항상 일치합니다.

정지:

```cmd
stop_offline.bat
```

den-api/den-web/inference 창을 종료하고 MySQL 을 안전하게 셧다운합니다.

---

## 4. 확인 (정상 동작 체크리스트)

- [ ] `http://<host>:3005/` 로드, 최초 접속 시 로그인/가입 화면이 뜬다 (단일 조직 모드이므로
      조직 생성/전환 화면은 보이지 않는다).
- [ ] `--admin-email` 로 지정한 이메일로 가입하면 자동으로 조직 소유자(owner) 권한이 부여된다.
- [ ] 대시보드에서 팀원 초대, 스킬/플러그인 화면이 정상 로드된다.
- [ ] 데스크톱 앱에서 `Add a worker` → `Connect remote` 로 이 Den Web URL 을 입력해 연결된다.
- [ ] (LAN 다중 PC) 관리자 권한으로
      `packaging\closed-network\scripts\allow_lan_firewall.cmd` 실행 후 다른 PC에서
      `http://<이 PC 의 IP>:3005/` 접속 확인.
- [ ] MySQL 포트(3306)는 이 PC 로컬에서만 접속되고 다른 PC 에서는 접속되지 않는다 (의도된 동작).

---

## 5. 일상 운영

| 작업 | 방법 |
|---|---|
| 기동 / 정지 | `start_offline.bat` / `stop_offline.bat` |
| 관리자/소유자 이메일 추가 | `ee\apps\den-api\.env` 의 `DEN_SINGLE_ORG_OWNER_EMAILS` / `DEN_BOOTSTRAP_ADMIN_EMAILS` 편집 후 `stop_offline.bat` → `start_offline.bat` |
| MySQL 자격증명 확인 | `data\mysql\.credentials` (비공개 유지) |
| LAN 노출 범위 변경 | `setup_offline.bat --local` 또는 `--allow-host=<IP>` 로 재실행 (세션 키는 유지되지만 CORS/인증 origin 은 새로 반영됨 — 재실행 후 기존 브라우저 세션 재로그인 필요할 수 있음) |
| 버전 업그레이드 | 인터넷 PC에서 새 브랜치/태그로 `offline_package.bat` 재실행 → 새 ZIP 을 반입 → 기존 `data\mysql\` 폴더는 보존한 채 앱 폴더만 교체 → `setup_offline.bat` 재실행 (마이그레이션은 증분 적용됨) |

---

## 6. 트러블슈팅

| 증상 | 원인 | 조치 |
|---|---|---|
| `setup_offline.bat` 이 "MySQL noinstall ZIP 을 찾을 수 없습니다" 로 실패 | 패키징 시 `offline_installers\` 에 MySQL ZIP 을 넣지 않음 | 인터넷 PC의 `packaging\closed-network\offline_installers\` 에 `mysql-8.4.x-winx64.zip` 을 넣고 `offline_package.bat` 재실행 |
| `start_offline.bat` 이 포트 사용 중 오류 | 이전 실행이 완전히 종료되지 않음 | `stop_offline.bat` 실행 후 재시도, 그래도 안 되면 작업 관리자에서 `mysqld.exe`/`node.exe` 프로세스 확인 |
| Den Web 로그인 후 바로 로그아웃되거나 CORS 오류 | 브라우저 접속 host 가 `.env` 에 기록된 origin 과 다름 | `setup_offline.bat --allow-host=<실제 접속 IP>` 로 재실행 후 `start_offline.bat` 재기동 |
| 첫 관리자 계정이 자동 생성되지 않음 | `--admin-email` 미지정 | `ee\apps\den-api\.env` 의 `DEN_SINGLE_ORG_OWNER_EMAILS`/`DEN_BOOTSTRAP_ADMIN_EMAILS` 를 채우고 `stop_offline.bat`/`start_offline.bat` 재기동 |
| Inference 창에서 모델 호출 실패 | 완전 폐쇄망(인터넷 egress 없음) — 정상 | Inference 는 `openrouter.ai` 프록시 기능이라 egress 가 필요합니다. 데스크톱 앱에서 자체 LLM 프로바이더 키를 직접 설정하는 경로는 영향받지 않습니다 |
| MySQL 재초기화하고 싶음 | 데이터 리셋 필요 | `stop_offline.bat` → `mysql\`, `data\mysql\` 폴더 삭제 → `setup_offline.bat` 재실행 (기존 데이터는 완전히 사라짐 — 백업 후 진행) |

---

## 7. 보안 주의

- **MySQL(3306)은 의도적으로 LAN 에 노출하지 않습니다** — `127.0.0.1` 전용이며
  `allow_lan_firewall.cmd` 도 MySQL 포트는 열지 않습니다. Den Web/API/Inference 세 서비스만
  LAN 에 노출됩니다.
- `data\mysql\.credentials` 와 `ee\apps\*\.env` 파일은 DB 비밀번호·세션 시크릿·DB 암호화 키를
  담고 있습니다 — 저장소에 커밋하거나 반출 매체에 남기지 마세요 (`.gitignore` 로 이미 제외됨).
- `DEN_PASSWORD_BREACH_SCREENING_ENABLED=false` 로 설정되어 Have I Been Pwned 등 외부 조회를
  하지 않습니다 (완전 폐쇄망 전제).
- `PROVISIONER_MODE=stub` 이므로 Daytona/Render 등 외부 워커 프로비저닝을 호출하지 않습니다.
- Inference 서비스는 선택 기능이며 `openrouter.ai` 로의 인터넷 egress 가 있어야 실제로
  동작합니다. 완전 폐쇄망에서는 이 프록시만 비활성 상태로 남고, 나머지 Den 기능(조직/팀/스킬/
  워커 연결)은 영향받지 않습니다.
- 단일 조직(single-org) 모드 배경과 소유자 부트스트랩 정책은
  `docs/single-org-mode-plan.md` 참고.
