---
name: remote-pane
description: 同じ Herdr タブで ssh 接続しているペイン（本番 PC など）に、herdr 経由でコマンドを送って調査・操作する。`/remote-pane <やりたいこと>` で使う。「ssh しているペインで」「本番 PC で」「隣のペインのリモートで」と頼まれたときにも使う。
---

# リモートペイン操作（remote-pane）

同じタブに、**ssh でリモート（多くは本番 PC）に接続しているペイン**がある。そのペインへ herdr でコマンドを送り、出力を読んで、ユーザーの依頼をこなす。

`/remote-pane` の後ろに続く文章が依頼内容。空なら何をするか一言だけ聞く。

herdr CLI の細かい使い方は `herdr` スキル（または `herdr pane` の出力）に従う。ここでは手順と安全ルールだけを決める。

## 0. 前提

- `herdr` CLI が使えれば動く。**`HERDR_ENV` などの環境変数の有無では止めない**（Codex のサンドボックスなどでは環境変数が渡らないことがある）。CLI がサーバーにつながらないときだけ、そう伝えて止める。
- 自分の手元のマシンでは作業しない。**コマンドはすべて ssh ペインに送る**（手元の Bash で `ssh host cmd` を新しく張るのもしない）。
- 相手は本番の可能性が高い。迷ったら止まって聞く。

## 1. ssh ペインを見つける

このスキルのディレクトリにある `find-ssh-pane.sh` を実行する（パスはこの SKILL.md と同じ場所）。

```bash
<このスキルのディレクトリ>/find-ssh-pane.sh
```

全ペインの前面プロセスを見て、`ssh` / `mosh` / `et` が動いているペインを JSON で返す。自分のペインは `HERDR_PANE_ID` があればそれを、なければプロセスの親子関係から割り出す。

```json
{"my_pane":"w4C:p1","candidates":[{"pane_id":"w4B:p3","tab_id":"w4B:t1","title":"...","cmdline":"ssh user@host","same_tab":true,"focused_tab":false}]}
```

選び方:

1. `same_tab: true` の候補が **ちょうど 1 つ**ならそれを使う。
2. 同じタブに無い（または `my_pane` が null）なら、ユーザーが名前を出したホストに `cmdline` が一致する候補が 1 つだけのときに限りそれを使う。
3. それ以外（0 個・複数・判断がつかない）は、`pane_id` / `cmdline` / `title` を並べてユーザーに選んでもらう。推測で選ばない。

スクリプトが使えないときは、`herdr pane list` と `herdr pane process-info --pane <id>` で同じことを手で調べる。

## 2. 状態と接続先を確かめる

1. 送る前に画面を読み、**シェルのプロンプトで待っている**ことを確かめる。

   ```bash
   herdr pane read <pane_id> --source recent-unwrapped --lines 40
   ```

   エディタ・`less`・`top`・実行中のコマンド・パスワード入力などが前面にあれば、何も送らずユーザーに伝えて止める。

2. 最初に接続先を確認し、ユーザーに一行で報告する（例: `prod-01 に deploy ユーザーで接続中`）。

   ```bash
   herdr pane run <pane_id> "hostname; whoami; pwd"
   ```

   依頼から想定されるホストと違いそうなら、先に進まず確認する。

## 3. コマンドを送って結果を読む

- 送るときは `herdr pane run <pane_id> "<command>"`（テキスト + Enter）。
- 終わりを確実に待つため、末尾に目印を付ける。

  ```bash
  herdr pane run <pane_id> "<command>; echo __RP_DONE_\$?__"
  herdr pane wait-output <pane_id> --regex '__RP_DONE_[0-9]+__' --source recent-unwrapped --timeout 60000
  herdr pane read <pane_id> --source recent-unwrapped --lines 200
  ```

  `\$?` はペイン側のシェルで展開させる（手元で展開させない）。終了コードも目印から読む。

- 出力が多くなりそうなコマンドは、最初から絞る（`| tail -n 100`、`| head`、`journalctl -n 200 --no-pager`、`grep` など）。
- ページャを起動させない（`--no-pager`、`| cat`、`PAGER=cat`、`SYSTEMD_PAGER=` などを付ける）。
- `tail -f`、`top`、`watch` のように終わらないコマンドや、対話を求めるコマンドは使わない。必要なら `timeout 10 ...` で区切る。
- タイムアウトしたら、まず画面を読んで状況を確かめる。同じコマンドを何度も送り直さない。止める必要があるときは、ユーザーに伝えてから `herdr pane send-keys <pane_id> ctrl+c` を送る。

## 4. 安全ルール

**確認なしで実行してよい**: 状態を見るだけのコマンド。

- `ls`, `cat`, `head`, `tail -n`, `grep`, `find`, `df`, `du`, `free`, `uptime`, `ps`, `ss`, `ip a`
- `systemctl status`, `journalctl --no-pager`, `docker ps`, `docker logs --tail`, `git status`, `git log`

**実行前に毎回確認する**: 状態を変えるもの。送る予定のコマンドをそのまま見せて、OK をもらってから送る。

- `sudo` を含むもの全部
- サービスの起動・停止・再起動、`reboot`, `shutdown`, `kill`
- ファイルの作成・編集・削除・移動・権限変更、リダイレクト `>` / `>>`
- パッケージの追加・更新・削除、`git pull` / `checkout` / `reset`、デプロイ系スクリプト
- DB への書き込み、マイグレーション

**やらない**:

- 秘密情報（`.env`、鍵、トークン、パスワード）の中身を表示する。存在確認やキー名だけにとどめる。
- 履歴やログを消す、監視を止めるなど、痕跡を消す操作。
- ssh ペインを閉じる、ssh を切断する（`exit` を送るなど）。ユーザーに頼まれたときだけ。

## 5. 報告

- 実行したコマンドと、その結果の要点を簡潔にまとめる。
- 状態を変える操作をしたなら、何をどう変えたか、元に戻す方法を書く。
- 推測と確認済みの事実を分けて書く。
