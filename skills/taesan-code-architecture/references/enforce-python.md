# Python

예제는 TS와 같다. 글 수정 권한(엔티티 규칙), 본문 허용 검사(포트), 글 수정(유스케이스).

## 구조

```
src/blog/
  domain/
    post.py            엔티티
    ports.py           포트 (typing.Protocol)
  application/
    edit_post.py       유스케이스
  adapters/
    anthropic_content_checker.py
    pg_post_repository.py
    http/posts_router.py
  main.py              조립 지점(DI는 여기서만)
```

## 코드

```python
# src/blog/domain/post.py
from dataclasses import dataclass
from typing import Literal

EditMode = Literal["admin", "author"]


@dataclass(frozen=True)
class User:
    id: int
    role: Literal["admin", "member"]


@dataclass
class Post:
    id: int
    author_id: int
    body: str

    def can_edit(self, user: User, mode: EditMode) -> bool:
        return user.role == "admin" if mode == "admin" else user.id == self.author_id
```

```python
# src/blog/domain/ports.py
from typing import Protocol

from blog.domain.post import Post


class ContentChecker(Protocol):
    async def is_allowed(self, body: str) -> bool: ...


class PostRepository(Protocol):
    async def find_by_id(self, post_id: int) -> Post | None: ...
    async def save(self, post: Post) -> None: ...
```

```python
# src/blog/application/edit_post.py
from blog.domain.ports import ContentChecker, PostRepository
from blog.domain.post import EditMode, User


class EditPost:
    def __init__(self, posts: PostRepository, checker: ContentChecker) -> None:
        self._posts = posts
        self._checker = checker

    async def run(self, user: User, post_id: int, body: str, mode: EditMode) -> None:
        post = await self._posts.find_by_id(post_id)
        if post is None:
            raise LookupError("post not found")
        if not post.can_edit(user, mode):
            raise PermissionError("forbidden")
        if not await self._checker.is_allowed(body):
            raise ValueError("content not allowed")
        post.body = body
        await self._posts.save(post)
```

```python
# src/blog/adapters/anthropic_content_checker.py
class AnthropicContentChecker:
    async def is_allowed(self, body: str) -> bool:
        # 외부 SDK 호출과 응답 해석은 여기서만 한다
        return True
```

```python
# src/blog/main.py — 조립 지점
from blog.adapters.anthropic_content_checker import AnthropicContentChecker
from blog.adapters.pg_post_repository import PgPostRepository
from blog.application.edit_post import EditPost

edit_post = EditPost(PgPostRepository(), AnthropicContentChecker())
```

`Protocol`은 상속 없이 모양으로 맞춘다. 그래서 **타입 검사기를 돌려야 빌드 타임에 잡힌다.** `is_allowed`가 `str`을 돌려주게 바뀌면 `main.py`의 `EditPost(...)` 줄에서 pyright(또는 mypy)가 실패한다. 타입 검사기 없이 실행만 하면 아무 에러 없이 돌다가 틀린 값이 흘러간다. Python에서는 타입 검사가 컴파일러 역할이다.

FastAPI의 `Depends`는 라우터(어댑터)에서만 쓴다. 유스케이스와 도메인은 생성자 인자로만 받는다.

## 경계 검사: import-linter

```bash
pip install import-linter   # 또는 uv add --dev import-linter
```

```toml
# pyproject.toml
[tool.importlinter]
root_packages = ["blog"]
include_external_packages = true

[[tool.importlinter.contracts]]
name = "의존은 바깥에서 안쪽으로만. 안쪽이 바깥 기능이 필요하면 blog.domain.ports에 포트를 정의하고 blog.adapters에서 구현하라"
type = "layers"
layers = [
    "blog.main",
    "blog.adapters",
    "blog.application",
    "blog.domain",
]

[[tool.importlinter.contracts]]
name = "domain과 application은 외부 패키지를 모른다. 포트를 정의하고 어댑터에서 패키지를 써라"
type = "forbidden"
source_modules = ["blog.domain", "blog.application"]
forbidden_modules = ["sqlalchemy", "psycopg", "httpx", "requests", "fastapi", "anthropic", "openai"]
```

```bash
lint-imports
```

- 패키지가 import 가능한 상태여야 한다. `src/` 구조면 `pip install -e .`(또는 `uv sync`)를 하거나 `PYTHONPATH=src lint-imports`로 돌린다.
- `layers`는 위에 있는 것이 아래를 import할 수 있고, 반대는 실패한다.
- 계약의 `name`이 실패 메시지 첫 줄에 나온다. 고치는 법을 이름에 쓴다.
- `forbidden`에 외부 패키지를 쓰려면 `include_external_packages = true`가 필요하고, 그 패키지가 설치돼 있어야 한다.

## 금지 API: ruff

```toml
# pyproject.toml
[tool.ruff.lint]
extend-select = ["TID251"]

[tool.ruff.lint.flake8-tidy-imports.banned-api]
"datetime.datetime.now".msg = "현재 시각을 직접 읽지 않는다. Clock 포트를 받아 clock.now()를 써라. 테스트에서 시각을 고정할 수 있다"
"time.sleep".msg = "sleep으로 순서 문제를 덮지 않는다. 준비 완료를 이벤트나 상태로 기다려라"

[tool.ruff.lint.per-file-ignores]
"src/blog/adapters/clock.py" = ["TID251"]
```

`banned-api`는 프로젝트 전체에 걸린다. 허용할 파일만 `per-file-ignores`로 푼다.

## 타입

```toml
[tool.pyright]
include = ["src"]
typeCheckingMode = "strict"
```

이미 타입이 없는 코드가 많으면 `strict`를 `domain`과 `application`에만 먼저 건다(pyright의 `strict = ["src/blog/domain", "src/blog/application"]`).

## 한 명령으로 묶기

```makefile
check:
	pyright && ruff check . && PYTHONPATH=src lint-imports && sh architecture/ratchet.sh
```
