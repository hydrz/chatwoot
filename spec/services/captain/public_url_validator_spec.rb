require 'rails_helper'
require 'resolv'

RSpec.describe Captain::PublicUrlValidator do
  before do
    allow(Resolv).to receive(:getaddresses).and_return(['93.184.216.34'])
  end

  it 'accepts public http and https URLs' do
    expect(described_class.valid?('https://docs.example.com/help')).to be(true)
  end

  it 'rejects private literals, credentials, and non-http schemes' do
    expect(described_class.valid?('http://127.0.0.1/secret')).to be(false)
    expect(described_class.valid?('http://10.0.0.5/internal')).to be(false)
    expect(described_class.valid?('https://user:pass@example.com/help')).to be(false)
    expect(described_class.valid?('file:///etc/passwd')).to be(false)
  end

  it 'rejects hostnames that resolve to private addresses' do
    allow(Resolv).to receive(:getaddresses).and_return(['192.168.1.10'])

    expect(described_class.valid?('https://internal.example.com/')).to be(false)
  end
end
