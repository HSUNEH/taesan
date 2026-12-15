# 교정을 검사로 바꾸기

사용자가 에이전트의 코드를 고치게 하는 순간이 이 스킬에서 가장 값진 입력이다. 그 교정이 한 번 쓰고 사라지면 다음 에이전트가 같은 실수를 한다. 규칙 파일에 한 줄 더 쓰면 언젠가 사정이 생겨 넘는다. 그래서 교정은 가능한 한 위 칸에서 해결한다.

## 네 칸

| 칸 | 방법 | 예 |
|---|---|---|
| 1. 구조·API | 잘못 쓸 수 없게 만든다 | 도메인이 현재 시각을 읽는 실수 → 시각을 `Clock` 포트로 받게 바꾸고 생성자에 넣는다. 직접 부를 수단이 없어진다 |
| 2. 린트·타입·컴파일 | 넘으면 에러 | `Date.now()` 금지 규칙, `domain`의 외부 import 금지, Rust 크레이트 분리 |
| 3. 테스트 | 동작이 틀리면 실패 | "작성자가 아니면 일반 모드에서 못 고친다" 테스트 |
| 4. 글 | 판단이 필요한 것만 | CLAUDE.md, AGENTS.md, 스킬. "이 API는 결제사 정책 때문에 하루 1회만 부른다"처럼 코드로 표현하기 어려운 맥락 |

판단 순서: 1칸으로 없앨 수 있는가 → 없으면 2칸으로 막을 수 있는가 → 3칸 → 4칸. 4칸으로 내려갈 때는 왜 위 칸이 안 되는지 한 줄 적는다.

### 규칙으로 인정하는 기준

글로 쓰는 규칙(4칸)이라도 아래 둘을 만족해야 남긴다. 만족하지 못하는 "좋은 습관"은 적지 않는다. 적을수록 진짜 규칙이 묻힌다.

- 어기면 무엇이 깨지는지 말할 수 있다(빌드, 테스트, 실행, 데이터, 보안, 다른 영역과의 계약).
- 어겼는지 diff를 보고 판정할 수 있다.

## 기록: architecture/corrections.md

```markdown
| 날짜 | 교정 | 칸 | 검사 | 비고 |
|---|---|---|---|---|
| 2026-12-15 | 도메인에서 Date.now() 호출 | 1 | Clock 포트 + eslint no-restricted-syntax | |
| 2026-12-16 | 렌더 스레드에서 메인 프로세스 코드 import | 2 | depcruise renderer-not-main | |
| 2026-12-18 | 환불은 결제 후 7일 이내 | 3 | refund.spec: 7일 경계 | DOMAIN.md 엔티티 규칙에도 추가 |
```

같은 교정이 두 번 나오면 그 칸이 약한 것이다. 한 칸 위로 올린다(글 → 린트, 린트 → 구조).

## 에러 메시지 쓰는 법

에이전트는 에러 메시지를 지시로 읽는다. 무엇이 금지인지가 아니라 **대신 무엇을 하라**를 쓴다.

| 못 쓴 메시지 | 잘 쓴 메시지 |
|---|---|
| Restricted import | domain은 DB를 모른다. 필요한 기능을 domain/ports에 포트로 정의하고 adapters에서 구현하라 |
| Do not use setTimeout | 타이머로 순서 문제를 덮지 않는다. 준비되는 시점을 이벤트나 상태로 표현하라. 꼭 필요하면 lib/schedule.ts |
| any is not allowed | any 대신 정확한 타입이나 unknown을 쓰고 좁혀라 |

## 우회 주석

에이전트는 막히면 주석으로 정당화하고 넘어간다. "일단 이렇게 둔다", "어쩔 수 없이", "HACK", "for now". 이 주석이 남으면 다음 에이전트는 그것을 허락으로 읽고 같은 우회를 복제한다.

- 우회 주석을 쓰지 않는다. 원인을 고치거나, 못 고치면 작업을 멈추고 사용자에게 알린 뒤 `corrections.md`에 남긴다.
- 주석 패턴은 `ratchet.tsv`에 넣어 늘지 않게 한다.
- 왜 이렇게 했는지 설명이 꼭 필요한 주석(외부 제약, 비직관적인 알고리즘의 근거)은 괜찮다. 기준은 "이 주석이 다음 사람에게 규칙을 어겨도 된다고 말하는가"다.

## ratchet 규칙 예

`architecture/ratchet.tsv` (탭 구분. 정규식은 POSIX ERE):

```
# 이름	정규식	경로	고치는 법
any	(: |as )any([^A-Za-z0-9_]|$)	src	any 대신 정확한 타입이나 unknown을 쓰고 좁혀라
ts-ignore	@ts-(ignore|expect-error)	src	타입 에러를 끄지 말고 원인을 고쳐라
workaround-comment	(//|#).*(HACK|workaround|for now|임시|일단)	src	우회를 주석으로 정당화하지 않는다. 원인을 고치거나 사용자에게 알리고 corrections.md에 남겨라
py-type-ignore	# type: ignore	src	타입 에러를 끄지 말고 원인을 고쳐라
rs-unwrap	\.unwrap\(\)	crates	unwrap 대신 에러를 돌려주거나, 불가능한 경우면 expect에 이유를 써라
rs-allow-disallowed	allow\(clippy::disallowed	crates	금지 API 예외를 늘리지 않는다. 감싼 API를 써라
```

```bash
cp <스킬>/scripts/ratchet.sh architecture/
sh architecture/ratchet.sh --init     # 처음 한 번
sh architecture/ratchet.sh            # 검사(check 명령에 넣는다)
sh architecture/ratchet.sh --update   # 줄었을 때 기준선 낮추기
```

**기준선을 올리지 않는다.** 스크립트는 늘어난 기준선을 거부한다. 정말 늘려야 하면(예: 외부 생성 코드가 들어옴) 사용자에게 이유를 말하고 승인받은 뒤 `ratchet-baseline.tsv`를 손으로 고치고, `corrections.md`의 비고에 이유와 승인을 적는다. 조용히 올리지 않는다.

## 검사는 돌린 결과로만 통과

- "검사를 통과했다"는 명령의 종료 코드를 본 뒤에만 말한다. 돌리지 못한 검사(도구가 없음, 설정 오류)는 통과가 아니라 실패다.
- 검사를 이번 작업에서 뺄 때는 뺀 검사와 이유를 전달 내용에 적는다.

## 범위 밖에서 발견한 것

작업 중 이번 범위가 아닌 곳에서 경계 위반이나 나쁜 패턴을 발견하면 그 자리에서 고치지 않는다. 범위가 번지고 diff가 커져 검증이 어려워진다. `architecture/findings.md`에 위치와 내용을 적고 전달할 때 알린다. 기준선에 이미 들어 있는 것이면 적지 않아도 된다.

## 훅 (선택)

도메인 파일을 고치기 전에 멈추게 하려면 `scripts/guard-domain.sh`를 Claude Code PreToolUse 훅으로 건다. 프로젝트 설정 파일을 바꾸는 일이므로 사용자에게 아래 내용을 보여주고 승인받는다.

```bash
cp <스킬>/scripts/guard-domain.sh architecture/
echo "architecture/.domain-unlocked" >> .gitignore
```

```json
// .claude/settings.json (프로젝트)
{
  "hooks": {
    "PreToolUse": [
      {
        "matcher": "Edit|Write|MultiEdit|NotebookEdit",
        "hooks": [
          { "type": "command", "command": "sh \"$CLAUDE_PROJECT_DIR\"/architecture/guard-domain.sh" }
        ]
      }
    ]
  }
}
```

- 보호 경로 파일을 고치려 하면 훅이 종료 코드 2로 막고, 에이전트에게 "허락을 받으라"는 메시지를 보낸다.
- 사용자가 허락하면 에이전트가 `architecture/.domain-unlocked`를 만들고 진행한다. 보고가 끝나면 지운다.
- 이것은 속도 방지턱이다. 에이전트가 모르고 도메인을 고치는 일을 막을 뿐, 마음먹고 우회하는 것까지 막지는 않는다. 실제 방어선은 경계 검사와 독립 검증이다.
- 셸 명령(`sed -i` 등)으로 고치는 경로는 이 훅이 보지 않는다. 그래서 `domain-report.sh`로 결과를 확인하는 단계는 훅이 있어도 뺄 수 없다.
