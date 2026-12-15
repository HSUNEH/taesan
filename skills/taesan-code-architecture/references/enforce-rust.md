# Rust

예제는 TS, Python과 같다. 글 수정 권한(엔티티 규칙), 본문 허용 검사(포트), 글 수정(유스케이스).

Rust는 경계를 **크레이트**로 나누면 컴파일러가 강제한다. `domain/Cargo.toml`에 어댑터 크레이트가 없으면 `use blog_adapters::...`는 그 자리에서 컴파일 에러다. 다른 언어처럼 경계 검사 도구를 따로 붙일 필요가 없다.

## 구조

```
Cargo.toml                 워크스페이스
crates/
  domain/                  엔티티, 포트(트레이트). 외부 의존 없음
  application/             유스케이스. domain만 의존
  adapters/                포트 구현(DB, 외부 API), HTTP 핸들러. domain, application 의존
  app/                     바이너리. 조립 지점(DI는 여기서만)
```

**크레이트 하나 안에서 `mod`로만 나누면 경계를 강제할 수 없다.** `use crate::adapters::...`가 그냥 통과한다. 작은 프로젝트라도 domain만큼은 별도 크레이트로 뺀다.

```toml
# Cargo.toml
[workspace]
resolver = "2"
members = ["crates/*"]

[workspace.lints.clippy]
disallowed_methods = "deny"
disallowed_types = "deny"
```

```toml
# crates/domain/Cargo.toml
[package]
name = "blog-domain"
version = "0.1.0"
edition = "2021"

[dependencies]
# 비워 둔다. 꼭 필요하면 thiserror처럼 바깥 세계와 상관없는 것만

[lints]
workspace = true
```

```toml
# crates/application/Cargo.toml
[package]
name = "blog-application"
version = "0.1.0"
edition = "2021"

[dependencies]
blog-domain = { path = "../domain" }

[lints]
workspace = true
```

## 코드

```rust
// crates/domain/src/lib.rs
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Role { Admin, Member }

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum EditMode { Admin, Author }

#[derive(Debug, Clone)]
pub struct User { pub id: u64, pub role: Role }

#[derive(Debug, Clone)]
pub struct Post { pub id: u64, pub author_id: u64, pub body: String }

impl Post {
    pub fn can_edit(&self, user: &User, mode: EditMode) -> bool {
        match mode {
            EditMode::Admin => user.role == Role::Admin,
            EditMode::Author => user.id == self.author_id,
        }
    }
}

#[derive(Debug)]
pub enum PortError { Unavailable(String) }

// 포트
pub trait ContentChecker {
    fn is_allowed(&self, body: &str) -> impl std::future::Future<Output = Result<bool, PortError>> + Send;
}

pub trait PostRepository {
    fn find_by_id(&self, id: u64) -> impl std::future::Future<Output = Result<Option<Post>, PortError>> + Send;
    fn save(&self, post: &Post) -> impl std::future::Future<Output = Result<(), PortError>> + Send;
}
```

```rust
// crates/application/src/lib.rs
use blog_domain::{ContentChecker, EditMode, PortError, PostRepository, User};

#[derive(Debug)]
pub enum EditError { NotFound, Forbidden, NotAllowed, Port(PortError) }

impl From<PortError> for EditError {
    fn from(e: PortError) -> Self { EditError::Port(e) }
}

pub struct EditPost<R, C> { posts: R, checker: C }

impl<R: PostRepository, C: ContentChecker> EditPost<R, C> {
    pub fn new(posts: R, checker: C) -> Self { Self { posts, checker } }

    pub async fn run(&self, user: &User, post_id: u64, body: &str, mode: EditMode) -> Result<(), EditError> {
        let mut post = self.posts.find_by_id(post_id).await?.ok_or(EditError::NotFound)?;
        if !post.can_edit(user, mode) { return Err(EditError::Forbidden); }
        if !self.checker.is_allowed(body).await? { return Err(EditError::NotAllowed); }
        post.body = body.to_owned();
        self.posts.save(&post).await?;
        Ok(())
    }
}
```

```rust
// crates/adapters/src/lib.rs
use blog_domain::{ContentChecker, PortError, Post, PostRepository};

pub struct AnthropicContentChecker;

impl ContentChecker for AnthropicContentChecker {
    async fn is_allowed(&self, _body: &str) -> Result<bool, PortError> {
        // 외부 SDK 호출과 응답 해석은 여기서만 한다
        Ok(true)
    }
}

pub struct PgPostRepository;

impl PostRepository for PgPostRepository {
    async fn find_by_id(&self, id: u64) -> Result<Option<Post>, PortError> {
        Ok(Some(Post { id, author_id: 1, body: String::new() }))
    }
    async fn save(&self, _post: &Post) -> Result<(), PortError> { Ok(()) }
}
```

```rust
// crates/app/src/main.rs — 조립 지점
use blog_adapters::{AnthropicContentChecker, PgPostRepository};
use blog_application::EditPost;

fn main() {
    let _edit_post = EditPost::new(PgPostRepository, AnthropicContentChecker);
}
```

`is_allowed`가 `Result<String, _>`을 돌려주게 바뀌면 `impl ContentChecker` 줄에서 컴파일이 실패한다.

### 비동기 포트와 `dyn`

- 위처럼 트레이트에 `async fn`(또는 `impl Future`를 돌려주는 메서드)을 두면 **제네릭으로만** 받을 수 있다. `Box<dyn ContentChecker>`는 컴파일되지 않는다. 에이전트가 이 지점에서 자주 헤매며 타입을 이리저리 바꾼다.
- 실행 중에 구현을 골라야 하면(설정값으로 업체 선택 등) `async-trait` 크레이트로 트레이트를 정의하고 `Arc<dyn ContentChecker + Send + Sync>`로 받는다. 이 선택은 포트를 정할 때 한 번 하고 `DOMAIN.md`의 "하지 않기로 한 것"이나 포트 표에 적는다.
- 반환 future에 `+ Send`를 붙여 두면 tokio 멀티스레드 런타임에서 그대로 쓸 수 있다.

## 금지 의존: cargo-deny

크레이트 분리가 같은 워크스페이스 안의 경계를 지킨다면, cargo-deny는 **외부 크레이트가 어디로 들어오는지**를 지킨다. 누군가 `domain/Cargo.toml`에 `sqlx`를 추가하는 것을 막는다.

```bash
cargo install --locked cargo-deny   # 또는 brew install cargo-deny
```

```toml
# deny.toml
[bans]
multiple-versions = "allow"
deny = [
    { crate = "sqlx", wrappers = ["blog-adapters"], reason = "DB는 어댑터만 안다. 필요한 기능은 blog-domain에 포트(트레이트)로 정의하고 blog-adapters에서 구현하라" },
    { crate = "reqwest", wrappers = ["blog-adapters"], reason = "외부 HTTP는 어댑터만 쓴다. 포트를 정의하라" },
    { crate = "axum", wrappers = ["blog-adapters", "blog-app"], reason = "웹 프레임워크는 어댑터와 조립 지점에만 둔다" },
]
```

```bash
cargo deny check bans
```

`wrappers`에 적은 크레이트만 그 의존을 직접 가질 수 있다. 다른 크레이트가 직접 의존하면 실패하고, `reason`이 메시지로 나온다.

## 금지 API: clippy

```toml
# clippy.toml (워크스페이스 루트)
disallowed-methods = [
    { path = "std::time::SystemTime::now", reason = "현재 시각을 직접 읽지 않는다. Clock 포트를 받아 clock.now()를 써라" },
    { path = "std::thread::sleep", reason = "sleep으로 순서 문제를 덮지 않는다. 준비 완료를 채널이나 상태로 기다려라" },
    { path = "std::option::Option::unwrap", reason = "unwrap 대신 에러를 돌려주거나, 불가능한 경우면 expect에 이유를 써라" },
]
```

- 꼭 써야 하는 곳(시계 어댑터 등)은 그 함수에 `#[allow(clippy::disallowed_methods)]`를 붙인다. 이 `allow`도 `ratchet.sh`로 개수를 묶어 두면 늘지 않는다.
- `unwrap` 금지는 기존 코드에 많으면 처음부터 `deny`로 걸지 말고 `ratchet.sh`로 기준선을 잡는다.

## 한 명령으로 묶기

```makefile
check:
	cargo clippy --workspace --all-targets -- -D warnings && cargo test --workspace && cargo deny check bans && sh architecture/ratchet.sh
```

clippy가 컴파일도 하므로 `cargo check`는 따로 넣지 않는다.
