# Git / PR 運用

このリポジトリでは、`main` への直接 push とローカルでの merge を行わず、作業ブランチから PR を作成して、ユーザーが GitHub 上で merge commit により merge します。

## 1. 基本ルール

- `main` への直接 push は禁止
- ローカルで `main` に merge しない
- 作業ブランチを push して PR を作成する
- PR の merge はユーザーが GitHub 上で行う
- マージ方式は **merge commit** を使う
  - squash merge / rebase merge は使わない
- merge 後は、ユーザーの指示に従って `main` を pull し、作業ブランチを削除する
- rebase / force push は禁止
- private リポジトリの間は `scripts/hooks/pre-push` で `main` への push を防ぐ
- public にしたら GitHub の ruleset で `main` を保護する

## 2. 作業の流れ

```sh
git checkout main
git pull
git checkout -b <branch-name>

# 実装・テスト

git add -A
git commit -m "<message>"
git push -u origin <branch-name>
```

push 後、表示される compare URL を開くか、GitHub の画面から PR を作成します。

### PR

- base: `main`
- compare: 作業ブランチ
- merge はユーザーが GitHub 上で行う
- merge 方式: **merge commit**
- squash / rebase は選ばない

### merge 後

ユーザーの指示に従って次を実行します。

```sh
git checkout main
git pull
git branch -d <branch-name>
# リモートブランチの削除を指示された場合のみ
git push origin --delete <branch-name>
```

## 3. pre-push フック

private リポジトリでは GitHub のブランチ保護が使えないため、`scripts/hooks/pre-push` で `main` への push を防止します。

### 有効化

```sh
git config core.hooksPath scripts/hooks
```

確認:

```sh
git config --get core.hooksPath
# scripts/hooks
```

### 無効化

```sh
git config --unset core.hooksPath
```

### フックの動作

Git は pre-push フックの標準入力に次を渡します。

```text
<local ref> <local sha> <remote ref> <remote sha>
```

`remote ref` が `refs/heads/main` の場合は、ブランチ削除を含めて push を拒否します。それ以外のブランチは許可します。

### フックのテスト

`refs/heads/main` への push は exit 1 になります。

```sh
printf 'refs/heads/main 0000000000000000000000000000000000000000 refs/heads/main 0000000000000000000000000000000000000000\n' \
  | scripts/hooks/pre-push
echo $?
# 1
```

ブランチ削除の形でも exit 1 になります。

```sh
printf '(delete) 0000000000000000000000000000000000000000 refs/heads/main 0000000000000000000000000000000000000000\n' \
  | scripts/hooks/pre-push
echo $?
# 1
```

作業ブランチは exit 0 になります。

```sh
printf 'refs/heads/feature 0000000000000000000000000000000000000000 refs/heads/feature 0000000000000000000000000000000000000000\n' \
  | scripts/hooks/pre-push
echo $?
# 0
```

### フックの限界

- このフックは事故防止用です
- `git push --no-verify` で回避できます
- private リポジトリでは GitHub 側の強制力がないため、フックを有効化していない環境では `main` への push を防げません
- public にしたら、GitHub の ruleset で `main` への直接 push、force push、削除を禁止してください

## 4. public 化後の ruleset

public リポジトリにしたら、GitHub の ruleset で `main` を保護します。

推奨する内容:

- `main` への直接 push を禁止
- pull request を必須にする
- 必須チェックが通るまで merge を禁止する
- force push を禁止する
- ブランチ削除を禁止する
- merge 方式は merge commit を使う

具体的なルール名・必須チェックは GitHub の画面で設定します。
