require 'spec_helper'

describe CopyTunerClient::DottedHash do
  describe '.to_h' do
    context '空のキーの場合' do
      it '空のハッシュを返すこと' do
        expect(described_class.to_h({})).to eq({})
      end
    end

    context '1階層のキーの場合' do
      it 'キーを文字列にしたハッシュを返すこと' do
        dotted_hash = { 'key' => 'test value', other_key: 'other value' }

        expect(described_class.to_h(dotted_hash)).to eq({ 'key' => 'test value', 'other_key' => 'other value' })
      end
    end

    context 'キーと値の配列の場合' do
      it 'ハッシュに変換して返すこと' do
        dotted_hash = [['key', 'test value'], ['other_key', 'other value']]

        expect(described_class.to_h(dotted_hash)).to eq({ 'key' => 'test value', 'other_key' => 'other value' })
      end
    end

    context '複数階層のblurbキーの場合' do
      it '正しくネストされたハッシュに変換されること' do
        dotted_hash = {
          'en.test.key' => 'en test value',
          'en.test.other_key' => 'en other test value',
          'fr.test.key' => 'fr test value',
        }

        converted_hash = described_class.to_h(dotted_hash)

        expect(converted_hash).to eq({
                                       'en' => {
                                         'test' => {
                                           'key' => 'en test value',
                                           'other_key' => 'en other test value',
                                         },
                                       },
                                       'fr' => {
                                         'test' => {
                                           'key' => 'fr test value',
                                         },
                                       },
                                     })
      end
    end

    context 'キーの競合がある場合' do
      it '子を持つキー自身の値を捨て、下位のキーを残すこと' do
        dotted_hash = {
          'en.test' => 'invalid value',
          'en.test.key' => 'en test value',
        }

        expect(described_class.to_h(dotted_hash)).to eq({ 'en' => { 'test' => { 'key' => 'en test value' } } })
      end
    end

    # NOTE: number.*.format 配下のキー（precision 等）は I18nBackend の local_first_key? ガードで
    # tree_cache をバイパスしローカル YAML 優先になるため、ここで型変換せず文字列のまま保持する。
    # （number_to_currency が壊れないことは i18n_backend_spec の number ローカル優先テストで担保）
    context 'number.*.format 配下の値を含む場合' do
      it '型変換せず値を文字列のまま保持する' do
        dotted_hash = {
          'en.number.currency.format.precision' => '2',
          'en.custom.precision' => 'custom_value',
        }

        converted_hash = described_class.to_h(dotted_hash)

        expect(converted_hash).to eq({
                                       'en' => {
                                         'number' => { 'currency' => { 'format' => { 'precision' => '2' } } },
                                         'custom' => { 'precision' => 'custom_value' },
                                       },
                                     })
      end
    end
  end

  describe '.conflict_keys' do
    context '有効なキーの場合' do
      it '空のハッシュを返すこと' do
        dotted_hash = {
          'ja.hoge.test' => 'test',
          'ja.hoge.fuga' => 'test',
        }

        expect(described_class.conflict_keys(dotted_hash)).to eq({})
      end
    end

    context '無効なキーの場合' do
      it '競合するキーが正しく検出されること' do
        dotted_hash = {
          'ja.hoge.test' => 'test',
          'ja.hoge.test.hoge' => 'test',
          'ja.hoge.test.fuga' => 'test',
          'ja.fuga.test.hoge' => 'test',
          'ja.fuga.test' => 'test',
        }

        conflicts = described_class.conflict_keys(dotted_hash)

        expect(conflicts).to eq({
                                  'ja.fuga.test' => %w[ja.fuga.test.hoge],
                                  'ja.hoge.test' => %w[ja.hoge.test.fuga ja.hoge.test.hoge],
                                })
      end
    end
  end
end
