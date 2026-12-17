# AGENTS.md

App Store Server APIのRubyクライアント。公開gemで、本番の課金処理から使われている。

## コマンド

- 準備: `docker compose run --rm gem bin/setup`
- 通常の確認: `docker compose run --rm gem bundle exec rspec spec/offline_spec.rb`（CIでも実行される）
- `spec/app_store_server_api_spec.rb`はAppleの実APIを呼び、`.env`の認証情報が必要。
  `rspec`や`rake`を引数なしで実行するとこれも走る。

## 守ること

- `.env`と秘密鍵は表示・コミットしない。
- `Utils::Decoder`の証明書チェーン検証を緩めない。0.1.1以前は検証結果を無視しており、
  偽造データが通っていた。変更時は不正なデータを拒否するspecも通すこと。
- Bearerトークンの有効期限を60分に近づけない。時計のずれでランダムに401になる。
- 公開メソッド、引数、例外クラスの変更は互換性に影響する。事前に確認し、CHANGELOGに書く。
- 修正や機能追加には、ネットワーク不要のspecを`spec/offline_spec.rb`に追加する。
- README、CHANGELOG、コードコメントは英語で書く。日本語なのはこのファイルだけ。
- gemspecは`git ls-files`のうち除外リスト以外をすべて同梱する。開発用ファイルを増やしたら除外リストに足す。

## リリース

- `lib/app_store_server_api/version.rb`、`Gemfile.lock`、`CHANGELOG.md`を揃えて更新する。
- `rake release`、タグ作成、pushは明示的に指示されたときだけ行う。
