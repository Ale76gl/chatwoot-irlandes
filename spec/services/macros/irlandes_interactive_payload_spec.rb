require 'rails_helper'

RSpec.describe Macros::IrlandesInteractivePayload do
  def parse(value)
    described_class.new(value.to_json)
  end

  let(:reply) do
    { 'mode' => 'reply', 'text' => '¿Querés un presupuesto?',
      'buttons' => [{ 'title' => 'Quiero', 'value' => 'presupuesto' }] }
  end

  it 'accepts three buttons in a single text message' do
    payload = parse(reply.merge('buttons' => (1..3).map { |n| { 'title' => "Opción #{n}", 'value' => "option_#{n}" } }))
    expect(payload.mode).to eq('reply')
    expect(payload.buttons.size).to eq(3)
  end

  it 'accepts an owned-media identifier with reply buttons' do
    expect(parse(reply.merge('media_blob_id' => '123')).media_blob_id).to eq('123')
  end

  it 'rejects four buttons' do
    expect { parse(reply.merge('buttons' => (1..4).map { |n| { 'title' => n.to_s, 'value' => n.to_s } })) }.to raise_error(ArgumentError)
  end

  it 'rejects duplicate IDs and overlong labels' do
    expect { parse(reply.merge('buttons' => [reply['buttons'][0]] * 2)) }.to raise_error(ArgumentError)
    expect { parse(reply.merge('buttons' => [{ 'title' => 'x' * 21, 'value' => '1' }])) }.to raise_error(ArgumentError)
  end

  it 'rejects arbitrary external fields' do
    expect { parse(reply.merge('url' => 'https://example.com')) }.to raise_error(ArgumentError)
  end

  it 'accepts only HTTPS CTA URLs with no attached media' do
    value = { 'mode' => 'url', 'text' => 'Ver el catálogo', 'url_label' => 'Abrir catálogo', 'url' => 'https://example.com/catalogo' }
    expect(parse(value).cta['url']).to eq('https://example.com/catalogo')
    expect { parse(value.merge('url' => 'http://example.com')) }.to raise_error(ArgumentError)
    expect { parse(value.merge('media_blob_id' => '55')) }.to raise_error(ArgumentError)
  end
end
