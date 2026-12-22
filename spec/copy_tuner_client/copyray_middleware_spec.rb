require 'spec_helper'
require 'copy_tuner_client/copyray_middleware'
require 'copy_tuner_client/copyray/marker'
require 'copy_tuner_client/copyray'
require 'copy_tuner_client/translation_log'

describe CopyTunerClient::CopyrayMiddleware do
  def marker(key)
    CopyTunerClient::Copyray::Marker.encode(key)
  end

  # NOTE: JS 挿入は Rails の ActionController::Base.helpers に依存するため、
  # Rewriter の効果だけを検証できるよう no-op にスタブする。
  def build_middleware(headers:, body:, status: 200)
    middleware = described_class.new(->(_env) { [status, headers, [body]] })
    allow(middleware).to receive(:append_js) { |html, *| html }
    middleware
  end

  before do
    CopyTunerClient.configure do |configuration|
      configuration.project_id = 1
      configuration.client = FakeClient.new
    end
  end

  context 'マーカートークンを含む HTML レスポンスのとき' do
    it 'マーカーを data-copyray-key 属性に書き換え、トークンを除去する' do
      body = "<html><body><p>#{marker('a.b')}Hello</p></body></html>"
      middleware = build_middleware(headers: { 'Content-Type' => 'text/html' }, body:)

      _status, _headers, response = middleware.call({})
      result = response.join

      expect(result).to include('data-copyray-key="a.b"')
      expect(result).not_to match CopyTunerClient::Copyray::Marker::SCAN_REGEXP
    end

    it '書き換え後のボディから Content-Length を再計算する' do
      body = "<html><body><p>#{marker('a.b')}Hello</p></body></html>"
      middleware = build_middleware(headers: { 'Content-Type' => 'text/html' }, body:)

      _status, out_headers, response = middleware.call({})
      expected_length = response.join.bytesize.to_s
      expect(out_headers['Content-Length']).to eq expected_length
    end
  end

  context '200 以外のステータスで HTML を返すとき' do
    [302, 429, 500].each do |status|
      it "#{status} ではマーカーを data-copyray-key 属性に書き換え、トークンを除去する" do
        body = "<html><body><p>#{marker('a.b')}Hello</p></body></html>"
        middleware = build_middleware(status:, headers: { 'Content-Type' => 'text/html' }, body:)

        _status, _headers, response = middleware.call({})
        result = response.join

        expect(result).to include('data-copyray-key="a.b"')
        expect(result).not_to match CopyTunerClient::Copyray::Marker::SCAN_REGEXP
      end
    end

    [204, 304].each do |status|
      it "#{status} はボディを持たないのでボディもヘッダも変えずに通過させる" do
        middleware = build_middleware(status:, headers: { 'Content-Type' => 'text/html' }, body: '')

        _status, result_headers, response = middleware.call({})

        expect(response.join).to eq ''
        expect(result_headers).to eq('Content-Type' => 'text/html')
      end
    end
  end

  context 'turbo stream レスポンスのとき' do
    # NOTE: append_js をスタブせず、turbo stream では JS を挿入しないことも検証する。
    let(:middleware) do
      headers = { 'Content-Type' => 'text/vnd.turbo-stream.html' }
      body =
        %(<turbo-stream action="replace" target="x"><template><p>#{marker('a.b')}Hello</p></template></turbo-stream>)
      described_class.new(->(_env) { [200, headers, [body]] })
    end

    it 'マーカーを data-copyray-key 属性に書き換え、トークンを除去する' do
      _status, _headers, response = middleware.call({})
      result = response.join

      expect(result).to include('data-copyray-key="a.b"')
      expect(result).not_to match CopyTunerClient::Copyray::Marker::SCAN_REGEXP
    end

    it 'html/body ラッパを付けず turbo-stream 断片のまま返す' do
      _status, _headers, response = middleware.call({})
      result = response.join

      expect(result).to start_with('<turbo-stream')
      expect(result).not_to include('<body>')
    end

    it 'ブートストラップ JS を挿入しない（断片なので）' do
      _status, _headers, response = middleware.call({})
      result = response.join

      expect(result).not_to include('window.CopyTuner')
      expect(result).not_to include('copytuner')
    end
  end

  context '下流の app を呼ぶとき' do
    it '下流の app に渡る env にフラグが立っている' do
      received_env = nil
      recording_app =
        ->(env) do
          received_env = env.dup
          [200, { 'Content-Type' => 'application/json' }, ['{}']]
        end
      described_class.new(recording_app).call({})
      expect(received_env[CopyTunerClient::Copyray::ENV_KEY]).to be true
    end
  end

  context 'HTML 以外のレスポンスのとき' do
    it '書き換えずにそのまま通過させる' do
      body = "{\"x\":\"#{marker('a.b')}\"}"
      middleware = build_middleware(headers: { 'Content-Type' => 'application/json' }, body:)

      _status, _headers, response = middleware.call({})
      expect(response.join).to eq body
    end
  end

  describe '#append_js' do
    # NOTE: append_js は private かつ Rails の view ヘルパー（javascript_tag 等）に依存する。
    # ここでは実体を呼び、ヘルパーは渡された script 本文をそのまま返す最小フェイクに差し替えて、
    # window.CopyTuner に keysSkipped が埋まることだけ検証する。
    def build_middleware_with_fake_helpers
      fake_helpers =
        Class.new {
          def javascript_tag(content, **_opts) = content
          def javascript_include_tag(*, **) = ''
        }.new
      middleware = described_class.new(->(_env) {})
      allow(middleware).to receive(:helpers).and_return(fake_helpers)
      middleware
    end

    context 'skipped が true のとき' do
      it 'window.CopyTuner に keysSkipped: true を出力する' do
        middleware = build_middleware_with_fake_helpers

        script = middleware.__send__(:append_js, '<html><body></body></html>', nil, skipped: true)

        expect(script).to include('keysSkipped: true')
      end
    end

    context 'skipped が false のとき' do
      it 'window.CopyTuner に keysSkipped: false を出力する' do
        middleware = build_middleware_with_fake_helpers

        script = middleware.__send__(:append_js, '<html><body></body></html>', nil, skipped: false)

        expect(script).to include('keysSkipped: false')
      end
    end
  end
end
