# Changelog

[English](CHANGELOG.md)

## v1.1.2

### 修正
- Microsoft Office / Teams を更新済みなのに「更新あり」のままになる問題を修正。これらは Microsoft AutoUpdate マニフェストのみを情報源とし、誤検知の原因だった Homebrew cask フォールバック（short版を cask の build版と比較して常に更新ありと判定）を廃止しました。

## v1.1.1

### 改善
- アプリが Homebrew Cask にマッチする場合は cask バージョンを「最新版」の権威とし、アプリ自前の Sparkle フィード（ベータ/先行版を配信することがある）は参照しないように変更。Sparkle は cask に無いアプリ専用に。
- GitHub Releases は cask が実リリースより先走った場合の引き下げ補正にのみ使用（cask より上には引き上げない）。
- Microsoft Office（Word / Excel / PowerPoint / Outlook / OneNote）と Teams を Microsoft AutoUpdate のマニフェストから直接検出。Homebrew cask の反映を待たず即座に更新ありに表示（アプリのビルド番号と比較）。
- Adobe Acrobat / Acrobat Reader を Adobe 公開の ARM バージョンマニフェストから検出（他の Creative Cloud アプリは公開マニフェストが無いため独自管理のまま）。

### 修正
- BetterDisplay が Sparkle フィードのベータ版（4.4.0）を、安定版 cask（4.3.4）に対して誤通知する問題

## v1.1.0

### 改善
- Homebrew Cask の照合を大幅強化
  - bundle ID を artifacts（quit / signal / pkgutil / launchctl）から抽出して照合
  - cask の .app 名も名前インデックスに追加し、表記ゆれに対応
  - `@` 付き固定版（例: parallels@20）より素のトークン（parallels）を優先
- Sparkle 対応を改善
  - appcast のバージョンを enclosure 属性 → item 子要素 → title の順でフォールバック取得
  - Sparkle が更新を返さない場合は Cask 比較へフォールバック
- バージョン比較を堅牢化
  - `0.4.13+1` などビルドメタデータ付き表記を正しく解析
  - short / build どちらの体系かを判定して比較（Sonos 等の誤検知を解消）
- formulae.brew.sh の Cask メタデータページへの ⓘ リンクを追加
- GitHub Releases のタグ解析を改善（`release-3.4.13` 形式に対応）
- Cask キャッシュの有効期間をチェック間隔に揃え、誤検知防止のため latest / プレビュー版を除外

### 修正
- Google Chrome / LM Studio / Parallels Desktop / Microsoft Office 等が検出されない問題
- Sonos がビルド番号の体系差で誤って更新ありと表示される問題

## v1.0.0
- 初回リリース
