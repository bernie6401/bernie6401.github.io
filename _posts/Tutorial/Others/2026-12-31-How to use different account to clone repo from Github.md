---
layout: post
title: "How to use different account to clone repo from Github"
date: 2026-12-31
category: "Tutorial｜Others"
tags: [Tutorial, Git, GitHub, SSH]
draft: false
toc: true
comments: true
published: true
---

# How to use different account to clone repo from Github
在同一台電腦上如果有多個 GitHub 帳號（例如公司帳號和個人帳號），需要分別存取不同的 repo 時，可以透過 SSH Key 搭配 SSH config 來自動切換，不用每次手動登入登出
<!-- more -->

## Prerequisite
* 已安裝 Git
* 已安裝 OpenSSH（Windows 11 預設已內建）
* 有兩個（或以上）的 GitHub 帳號

## Step 1 - 為每個帳號產生獨立的 SSH Key
開啟終端機，分別產生兩組 key，用不同的檔名區分：

```bash
# 第一個帳號
ssh-keygen -t ed25519 -C "account-a@example.com" -f ~/.ssh/id_ed25519_account_a

# 第二個帳號
ssh-keygen -t ed25519 -C "account-b@example.com" -f ~/.ssh/id_ed25519_account_b
```

> `-C` 後面的 email 只是備註，方便辨識，不影響功能。passphrase 可設可不設

產生完成後，`~/.ssh/` 底下會多出四個檔案：
```
id_ed25519_account_a      # 私鑰
id_ed25519_account_a.pub  # 公鑰
id_ed25519_account_b
id_ed25519_account_b.pub
```

## Step 2 - 把公鑰加到對應的 GitHub 帳號
1. 複製公鑰內容：
    ```bash
    # 第一個帳號
    cat ~/.ssh/id_ed25519_account_a.pub

    # 第二個帳號
    cat ~/.ssh/id_ed25519_account_b.pub
    ```
2. 登入對應的 GitHub 帳號
3. 進入 **Settings** > **SSH and GPG keys** > **New SSH key**
4. Title 自訂（例如 `My Laptop - Account A`），把公鑰貼上，儲存
5. 兩個帳號各自操作一次

## Step 3 - 設定 SSH Config
編輯（或新建） `~/.ssh/config`：

```
# 第一個帳號
Host github-account-a
    HostName github.com
    User git
    IdentityFile ~/.ssh/id_ed25519_account_a

# 第二個帳號
Host github-account-b
    HostName github.com
    User git
    IdentityFile ~/.ssh/id_ed25519_account_b
```

> `Host` 後面的名稱可以自訂，之後 clone 時會用到。`HostName` 一律填 `github.com`

## Step 4 - Clone Repo
根據要用哪個帳號，把 `github.com` 替換成對應的 Host 名稱：

```bash
# 用第一個帳號 clone
git clone git@github-account-a:some-org/some-repo.git

# 用第二個帳號 clone
git clone git@github-account-b:another-user/another-repo.git
```

## Step 5 - 設定 Per-Repo 的 Git 使用者資訊
進入 clone 下來的 repo，設定該 repo 專屬的 commit 身份（不加 `--global`，只影響這個 repo）：

```bash
cd some-repo
git config user.name "Account A"
git config user.email "account-a@example.com"
```

這樣 commit 時就會用對應的身份，不會搞混。

## 已經 Clone 的 Repo 怎麼改？
如果之前已經用 HTTPS 或預設 SSH clone 了 repo，只要改 remote URL 即可：

```bash
# 查看目前的 remote
git remote -v

# 改成對應帳號的 Host
git remote set-url origin git@github-account-a:some-org/some-repo.git
```

## 驗證連線
可以用以下指令確認 SSH 設定是否正確：

```bash
ssh -T github-account-a
ssh -T github-account-b
```

成功的話會看到：
```
Hi <username>! You've successfully authenticated, but GitHub does not provide shell access.
```

其中 `<username>` 應該分別顯示兩個帳號各自的 GitHub 使用者名稱。
