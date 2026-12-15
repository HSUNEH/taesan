# TypeScript

예제는 모든 언어 공통이다. 글 수정 권한(엔티티 규칙), 본문 허용 검사(포트), 글 수정(유스케이스).

## 구조

```
src/
  domain/
    post.ts            엔티티
    ports.ts           포트
  application/
    edit-post.ts       유스케이스
  adapters/
    anthropic-content-checker.ts
    pg-post-repository.ts
    http/posts-controller.ts
  main.ts              조립 지점(DI는 여기서만)
```

## 코드

```ts
// src/domain/post.ts
export type User = { id: number; role: 'admin' | 'member' };
export type EditMode = 'admin' | 'author';

export class Post {
  constructor(readonly id: number, readonly authorId: number, public body: string) {}

  canEdit(user: User, mode: EditMode): boolean {
    return mode === 'admin' ? user.role === 'admin' : user.id === this.authorId;
  }
}
```

```ts
// src/domain/ports.ts
import type { Post } from './post';

export interface ContentChecker {
  isAllowed(body: string): Promise<boolean>;
}
export interface PostRepository {
  findById(id: number): Promise<Post | null>;
  save(post: Post): Promise<void>;
}
```

```ts
// src/application/edit-post.ts
import type { ContentChecker, PostRepository } from '../domain/ports';
import type { EditMode, User } from '../domain/post';

export class EditPost {
  constructor(private posts: PostRepository, private checker: ContentChecker) {}

  async run(user: User, postId: number, body: string, mode: EditMode) {
    const post = await this.posts.findById(postId);
    if (!post) throw new Error('post not found');
    if (!post.canEdit(user, mode)) throw new Error('forbidden');
    if (!(await this.checker.isAllowed(body))) throw new Error('content not allowed');
    post.body = body;
    await this.posts.save(post);
  }
}
```

```ts
// src/adapters/anthropic-content-checker.ts
import type { ContentChecker } from '../domain/ports';

export class AnthropicContentChecker implements ContentChecker {
  async isAllowed(body: string): Promise<boolean> {
    // 외부 SDK 호출과 응답 해석은 여기서만 한다
    return true;
  }
}
```

```ts
// src/main.ts — 조립 지점
const editPost = new EditPost(new PgPostRepository(pool), new AnthropicContentChecker());
```

`AnthropicContentChecker`의 `isAllowed`가 `Promise<string>`을 돌려주게 바뀌면 `tsc`가 실패한다. 업체를 바꿀 때 바뀌는 파일은 어댑터 하나와 `main.ts` 한 줄이다.

NestJS를 쓰면 `@Injectable()`과 `@Inject(TOKEN)`은 어댑터, 컨트롤러, 모듈에만 둔다. 유스케이스를 Nest 프로바이더로 등록할 때는 모듈에서 `useFactory`로 생성자를 부른다. 도메인과 유스케이스 파일에 `@nestjs/*` import가 생기면 아래 검사에 걸린다.

## 경계 검사: dependency-cruiser

```bash
npm i -D dependency-cruiser eslint typescript-eslint
```

```js
// .dependency-cruiser.cjs
module.exports = {
  forbidden: [
    {
      name: 'domain-is-pure',
      severity: 'error',
      comment: 'domain은 바깥을 모른다. 필요한 기능은 src/domain/ports.ts에 포트로 정의하고 src/adapters에서 구현하라.',
      from: { path: '^src/domain' },
      to: { path: '^src/(application|adapters)|^src/main\\.ts$' },
    },
    {
      name: 'domain-no-packages',
      severity: 'error',
      comment: 'domain은 외부 패키지를 import하지 않는다. 포트를 정의하고 어댑터에서 패키지를 써라.',
      from: { path: '^src/domain' },
      to: { dependencyTypes: ['npm', 'npm-dev', 'npm-optional', 'npm-peer', 'npm-no-pkg', 'npm-unknown', 'core'] },
    },
    {
      name: 'application-only-domain',
      severity: 'error',
      comment: '유스케이스는 domain만 안다. 구현이 필요하면 포트를 생성자로 받아라. 조립은 src/main.ts에서 한다.',
      from: { path: '^src/application' },
      to: { path: '^src/adapters|^src/main\\.ts$' },
    },
    {
      name: 'application-no-packages',
      severity: 'error',
      comment: '유스케이스는 외부 패키지를 직접 쓰지 않는다. 포트를 통해 받아라.',
      from: { path: '^src/application' },
      to: { dependencyTypes: ['npm', 'npm-dev', 'npm-optional', 'npm-peer', 'npm-no-pkg', 'npm-unknown'] },
    },
    {
      name: 'no-circular',
      severity: 'error',
      comment: '순환 의존이다. 공통으로 필요한 것을 안쪽(domain)으로 옮기거나 포트로 끊어라.',
      from: {},
      to: { circular: true },
    },
  ],
  options: {
    doNotFollow: { path: 'node_modules' },
    tsPreCompilationDeps: true,
    tsConfig: { fileName: 'tsconfig.json' },
  },
};
```

```bash
npx depcruise src --config .dependency-cruiser.cjs -T err-long
```

`-T err-long`이면 `comment`가 위반 줄 아래에 출력된다(기본 출력은 규칙 이름만 보여준다). 이 문장이 에이전트가 읽는 고치는 법이다.

## 금지 API: ESLint

flat config(`eslint.config.js`) 기준. 편집기에서 바로 빨간 줄이 뜨므로 dependency-cruiser와 같이 둔다.

```js
// eslint.config.js (일부)
import tseslint from 'typescript-eslint';

export default [
  tseslint.configs.base,   // TS 파서. 이미 typescript-eslint 설정이 있으면 그것을 쓴다
  {
    files: ['src/domain/**/*.ts', 'src/application/**/*.ts'],
    rules: {
      'no-restricted-imports': ['error', {
        patterns: [{
          group: ['**/adapters/**', '**/main', '@nestjs/*', 'typeorm', 'pg', 'openai', '@anthropic-ai/*'],
          message: '도메인과 유스케이스는 바깥을 모른다. 포트(src/domain/ports.ts)를 정의하고 어댑터에서 구현하라.',
        }],
      }],
      'no-restricted-syntax': ['error', {
        selector: "CallExpression[callee.object.name='Date'][callee.property.name='now'], NewExpression[callee.name='Date'][arguments.length=0]",
        message: '도메인에서 현재 시각을 직접 읽지 않는다. Clock 포트를 받아 clock.now()를 써라. 테스트에서 시각을 고정할 수 있다.',
      }],
    },
  },
  {
    files: ['src/**/*.tsx'],
    ignores: ['src/lib/hooks/**/*.tsx'],
    rules: {
      'no-restricted-imports': ['error', {
        paths: [{
          name: 'react',
          importNames: ['useEffect', 'useLayoutEffect'],
          message: '제품 코드에서 useEffect를 직접 쓰지 않는다. 데이터는 src/lib/hooks의 useQuery 계열, 구독은 useSubscription을 써라.',
        }],
      }],
    },
  },
  {
    files: ['src/{adapters,ui}/**/*.{ts,tsx}'],
    rules: {
      'no-restricted-syntax': ['error', {
        selector: "CallExpression[callee.name=/^(setTimeout|requestAnimationFrame|requestIdleCallback)$/]",
        message: '타이머로 순서 문제를 덮지 않는다. 상태가 준비되는 시점을 이벤트나 상태 변화로 표현하라. 꼭 필요하면 src/lib/schedule.ts를 써라.',
      }],
    },
  },
];
```

- `files`는 확장자까지 쓴다(`src/domain/**/*.ts`). ESLint는 `.ts`, `.tsx`를 기본으로 검사하지 않아서 `src/domain/**`만 쓰면 아무 파일도 검사하지 않고 지나간다.
- 같은 파일에 `no-restricted-syntax`를 두 블록에서 걸면 뒤의 설정이 앞을 덮는다. 같은 `files`에 걸리는 셀렉터는 한 블록에 배열로 모은다.
- 금지 목록은 프로젝트에 맞게 바꾼다. 목록의 예는 "잘 쓰려면 판단이 필요해서 에이전트가 자주 잘못 쓰는 것"이다.

## 타입

`tsconfig.json`에 `"strict": true`, `"noUncheckedIndexedAccess": true`. `any`는 ESLint `@typescript-eslint/no-explicit-any`를 `error`로 두고, 이미 많으면 `ratchet.sh`로 기준선을 잡는다.

## 한 명령으로 묶기

```json
// package.json
{
  "scripts": {
    "check": "tsc --noEmit && eslint . && depcruise src --config .dependency-cruiser.cjs -T err-long && sh architecture/ratchet.sh"
  }
}
```

`ratchet.sh`는 스킬의 `scripts/ratchet.sh`를 프로젝트 `architecture/`에 복사해 쓴다.

패키지 import 금지 규칙(`domain-no-packages`)은 패키지가 설치돼 있어야 잡힌다. 설치되지 않은 패키지는 `tsc`가 먼저 실패시킨다.
