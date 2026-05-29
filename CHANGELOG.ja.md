# Changelog

[English](CHANGELOG.md)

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
