---
paths:
  - "spec/**/*_spec.rb"
---

# RSpec `let` を効果的に使うルール

出典: [RSpec: 5 Rules for Using `let` Effectively](https://toppa.com/2026/rspec-5-rules-for-using-let-effectively/)

`let` の効果的な使い方には5つのルールがある。このうち **R2 / R3 は RuboCop Cop が自動チェック
する**ため、ここでは静的解析にそぐわない **R1 / R4 / R5** を spec 作成・レビュー時の判断基準として扱う。

| # | ルール | チェック手段 |
|---|--------|------------|
| R1 | まずインラインで書き、3回以上重複してから `let` に抽出する | 本ルール（人間/Claude の判断） |
| R2 | 1コンテキストの `let` は最大5個まで | Cop `RSpec/MultipleMemoizedHelpers` |
| R3 | 子コンテキストで親の `let` をオーバーライドしない | Cop `Sgcop/Rspec/NoLetOverride` |
| R4 | `let` はそのコンテキストの全テストが使う場所にだけ置く | 本ルール |
| R5 | `let` に副作用（アクション）を書かない | 本ルール |

以下、spec を書く/レビューするときは R1・R4・R5 に従うこと。

## R1: インライン優先 — 3回重複してから `let` に抽出する

セットアップは**まずテストブロック（`it` / `example`）の中にインラインで書く**。同一のセットアップが
**3回以上**出現して初めて `let` に抽出する。1〜2回の重複で先回りして `let` 化しない。

可読性・自己完結性（DAMP: Descriptive And Meaningful Phrases）を、早すぎる DRY 化より優先する。
テストは「そのブロックだけ読めば何をしているか分かる」状態が望ましく、`let` への早すぎる抽出は
セットアップを離れた場所へ追いやって読みにくくする。

```ruby
# 避ける: 1か所でしか使わないのに let に抽出している（インラインで十分）
describe '#full_name' do
  let(:user) { User.new(first_name: 'Taro', last_name: 'Yamada') }

  it '名と姓を半角スペースで連結して返すこと' do
    expect(user.full_name).to eq 'Taro Yamada'
  end
end

# 良い: そのテスト内で完結。何を検証しているか一目で分かる
describe '#full_name' do
  it '名と姓を半角スペースで連結して返すこと' do
    user = User.new(first_name: 'Taro', last_name: 'Yamada')
    expect(user.full_name).to eq 'Taro Yamada'
  end
end
```

同じ `user` を3つ以上の example が使うようになったら、そこで初めて `let(:user)` に抽出してよい。

### 「同一のセットアップ」の判定基準（回数のカウント方法）

R1 でいう「同一のセットアップ」とは、コードの形だけでなく**入力値まで含めて同一**であることを指す。

`result = Calculator.new(input).call` のように、コードの形は同じでも example ごとに異なる入力
（そのテストの**主題**となる値）を受け取っているだけの行は、何回出現しても「3回以上の重複」として
カウントせず、`let` 抽出の対象にしない。これを `let` に抽出すると、その行が依存する入力（例: `input`）
も別の `let` へ追いやることになり、「その example だけ読めば何を検証しているか分かる」という R1
本来の目的（DAMP）を損なうため。

### 回数基準と DAMP が食い違う場合の優先順位

「3回以上出現したら抽出する」という回数の基準と、「インラインの方が読みやすい」という DAMP の基準が
食い違う場合は、**回数よりも読みやすさを優先する**。判断に迷ったら「その example だけを読んで、
入力と期待値が分かるか」を基準にする。分かるならインラインのままでよい。

```ruby
# 避ける: example ごとに異なる入力が let 経由の間接参照になり、it から離れている
describe '#call' do
  let(:result) { Calculator.new(input).call }

  context '入力が10の場合' do
    let(:input) { 10 }

    it '2倍の値を返す' do
      expect(result).to eq 20
    end
  end
end

# 良い: it 内に input と result を書き、その example だけで完結させる
describe '#call' do
  context '入力が10の場合' do
    it '2倍の値を返す' do
      input = 10
      result = Calculator.new(input).call

      expect(result).to eq 20
    end
  end
end
```

**R4 によるスコープ押し下げ後の再判定**: R4 に従って `let` をより狭い `context` へ押し下げた結果、
その `context` 内での使用回数が3回未満になることがある。この場合、押し下げ後もなお2個以上の
example が共有しているなら `let` のままでよい（3回という閾値は新規に `let` を書き起こす時の
基準であり、既存の `let` を再度インライン化すべきかどうかの基準ではない）。押し下げた結果
使用箇所が1個だけになった場合は、その example 内にインライン化する。

## R4: そのコンテキストの全テストで使う `let` だけを置く

`let` は、それが定義されたコンテキスト（`describe` / `context`）内の**すべてのテストが実際に使う**
場合にだけ置く。一部のテストしか使わない `let` は、それを使うテストだけを囲む**より狭い `context`
へ押し下げる**。

コンテキストの全テストで使われない `let` は "mystery guest"（テスト本文からは見えない隠れた依存）を
生み、どの `let` がどのテストに効いているのかを追いにくくする。

ここでの「使う」とは、テスト本文からの直接参照だけでなく、以下も含む:
- 他の `let` の定義内から参照されている（間接参照）
- `let!` による DB 永続化などの副作用そのものに依存している（変数名を一切参照しなくても、
  その副作用が起きている前提でテストが書かれていれば「使っている」とみなす）

```ruby
# 避ける: admin は「管理者の場合」のテストしか使わないのにトップレベルにある
describe Article do
  let(:article) { create(:article) }
  let(:admin) { create(:user, :admin) } # 直下の it では未使用

  it '著者は編集できること' do
    expect(article.editable_by?(article.author)).to be true
  end

  it '著者以外の一般ユーザーは編集できないこと' do
    other_user = create(:user)

    expect(article.editable_by?(other_user)).to be false
  end

  context '管理者の場合' do
    it '他人の記事を編集できること' do
      expect(article.editable_by?(admin)).to be true
    end

    it '他人の記事を削除できること' do
      expect(article.deletable_by?(admin)).to be true
    end
  end
end

# 良い: admin を使うテストだけを囲む context に押し下げる
describe Article do
  let(:article) { create(:article) }

  it '著者は編集できること' do
    expect(article.editable_by?(article.author)).to be true
  end

  it '著者以外の一般ユーザーは編集できないこと' do
    other_user = create(:user)

    expect(article.editable_by?(other_user)).to be false
  end

  context '管理者の場合' do
    let(:admin) { create(:user, :admin) }

    it '他人の記事を編集できること' do
      expect(article.editable_by?(admin)).to be true
    end

    it '他人の記事を削除できること' do
      expect(article.deletable_by?(admin)).to be true
    end
  end
end
```

## R5: `let` に副作用（アクション）を書かない

`let` は**値の定義**に使う。`create` などによるテストデータの用意は `let` / `let!` に書いてよい。
一方、テスト対象の操作や外部への作用（API 呼び出し・メール送信・支払い処理など）は `let` に書かない。

`let` は参照されて初めて評価される遅延評価のため、こうした操作を `let` に置くと「いつ実行されるか」が
参照有無に依存して不安定になる。実行タイミングが明確な場所に、役割に応じて置く:

- 前提を整える操作（Arrange）: `before` か `it` 内
- テスト対象の操作（Act）: 必ず `it` 内

```ruby
# 避ける: let の中でテスト対象の操作（メール送信）を実行している
describe 'NotificationMailer.welcome' do
  let(:send_result) { NotificationMailer.welcome(create(:user, email: 'taro@example.com')).deliver_now }

  it 'ユーザーのメールアドレス宛に送信すること' do
    emails = capture_emails { send_result }

    expect(emails.map(&:to)).to eq [['taro@example.com']]
  end
end

# 良い: テスト対象の操作は it 内に書く
describe 'NotificationMailer.welcome' do
  it 'ユーザーのメールアドレス宛に送信すること' do
    user = create(:user, email: 'taro@example.com')

    emails = capture_emails { NotificationMailer.welcome(user).deliver_now }

    expect(emails.map(&:to)).to eq [['taro@example.com']]
  end
end
```

なお `let!` で `create(...)` する場合は、参照されなくても毎回レコードが作られるため、そのセットアップが
**そのコンテキストの全テストで本当に必要か**（R4）を併せて検討すること。一部のテストだけが必要とするなら
狭いコンテキストへ押し下げる。
