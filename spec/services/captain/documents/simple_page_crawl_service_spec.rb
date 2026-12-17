require 'rails_helper'
require 'resolv'

RSpec.describe Captain::Documents::SimplePageCrawlService, type: :service do
  before do
    allow(Resolv).to receive(:getaddresses).and_return(['93.184.216.34'])
  end

  def html_page(title:, heading:, body:)
    <<~HTML
      <html>
        <head><title>#{title}</title></head>
        <body>
          <nav>Navigation menu</nav>
          <header>Header menu</header>
          <main><h1>#{heading}</h1><p>#{body}</p></main>
          <script>window.secret = true;</script>
          <footer>Footer text</footer>
        </body>
      </html>
    HTML
  end

  it 'collects same-host pages from a sitemap and converts them to Markdown' do
    sitemap = <<~XML
      <?xml version="1.0" encoding="UTF-8"?>
      <urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">
        <url><loc>https://docs.example.com/</loc></url>
        <url><loc>https://docs.example.com/guide</loc></url>
        <url><loc>https://other.example.com/out-of-scope</loc></url>
      </urlset>
    XML
    stub_request(:get, 'https://docs.example.com/sitemap.xml').to_return(status: 200, body: sitemap)
    stub_request(:get, 'https://docs.example.com/')
      .to_return(body: html_page(title: 'Home', heading: 'Welcome', body: 'Root page content'))
    stub_request(:get, 'https://docs.example.com/guide')
      .to_return(body: html_page(title: 'Guide', heading: 'Getting started', body: 'Guide page content'))

    pages = described_class.new('https://docs.example.com/').perform

    expect(pages.map { |page| page[:external_link] }).to eq(
      ['https://docs.example.com/', 'https://docs.example.com/guide']
    )
    root_page = pages.first
    expect(root_page[:name]).to eq('Home')
    expect(root_page[:content]).to include('Welcome')
    expect(root_page[:content]).to include('Root page content')
    expect(root_page[:content]).not_to include('Navigation menu')
    expect(root_page[:content]).not_to include('window.secret')
    expect(pages.last[:name]).to eq('Guide')
  end

  it 'follows a sitemap index one level deep' do
    index = <<~XML
      <?xml version="1.0" encoding="UTF-8"?>
      <sitemapindex xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">
        <sitemap><loc>https://docs.example.com/sitemap-pages.xml</loc></sitemap>
      </sitemapindex>
    XML
    pages_xml = <<~XML
      <?xml version="1.0" encoding="UTF-8"?>
      <urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">
        <url><loc>https://docs.example.com/changelog</loc></url>
      </urlset>
    XML
    stub_request(:get, 'https://docs.example.com/sitemap.xml').to_return(body: index)
    stub_request(:get, 'https://docs.example.com/sitemap-pages.xml').to_return(body: pages_xml)
    stub_request(:get, 'https://docs.example.com/').to_return(body: html_page(title: 'Home', heading: 'Home', body: 'Root'))
    stub_request(:get, 'https://docs.example.com/changelog')
      .to_return(body: html_page(title: 'Changelog', heading: 'Updates', body: 'Changes'))

    pages = described_class.new('https://docs.example.com/').perform

    expect(pages.map { |page| page[:external_link] }).to include('https://docs.example.com/changelog')
  end

  it 'falls back to links from the home page and skips private-network links' do
    html = <<~HTML
      <html><head><title>Home</title></head><body>
        <a href="/about">About</a>
        <a href="http://127.0.0.1/secret">Loopback</a>
        <a href="http://10.0.0.5/internal">Private</a>
        <a href="https://external.example.org/page">External</a>
      </body></html>
    HTML
    stub_request(:get, 'https://docs.example.com/sitemap.xml').to_return(status: 404)
    stub_request(:get, 'https://docs.example.com/').to_return(body: html)
    stub_request(:get, 'https://docs.example.com/about').to_return(body: html_page(title: 'About', heading: 'About', body: 'About us'))

    pages = described_class.new('https://docs.example.com/').perform

    expect(pages.map { |page| page[:external_link] }).to eq(['https://docs.example.com/', 'https://docs.example.com/about'])
    expect(WebMock).not_to have_requested(:get, 'http://127.0.0.1/secret')
    expect(WebMock).not_to have_requested(:get, 'http://10.0.0.5/internal')
  end

  it 'skips private-network links from the sitemap' do
    sitemap = <<~XML
      <?xml version="1.0" encoding="UTF-8"?>
      <urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">
        <url><loc>https://docs.example.com/</loc></url>
        <url><loc>https://docs.example.com/public</loc></url>
        <url><loc>http://127.0.0.1/admin</loc></url>
        <url><loc>http://192.168.1.20/internal</loc></url>
      </urlset>
    XML
    stub_request(:get, 'https://docs.example.com/sitemap.xml').to_return(body: sitemap)
    stub_request(:get, 'https://docs.example.com/').to_return(body: html_page(title: 'Home', heading: 'Home', body: 'Root'))
    stub_request(:get, 'https://docs.example.com/public')
      .to_return(body: html_page(title: 'Public', heading: 'Public', body: 'Public page'))

    pages = described_class.new('https://docs.example.com/').perform

    expect(pages.map { |page| page[:external_link] }).to eq(['https://docs.example.com/', 'https://docs.example.com/public'])
    expect(WebMock).not_to have_requested(:get, %r{127\.0\.0\.1})
    expect(WebMock).not_to have_requested(:get, %r{192\.168\.1\.20})
  end

  it 'rejects private-network start URLs and URLs with credentials' do
    expect { described_class.new('http://127.0.0.1/').perform }
      .to raise_error(Captain::Documents::SimplePageCrawlService::CrawlError)
    expect { described_class.new('https://user:pass@docs.example.com/') }
      .to raise_error(Captain::Documents::SimplePageCrawlService::CrawlError)
  end

  it 'validates redirect hops against SSRF rules' do
    stub_request(:get, 'https://docs.example.com/sitemap.xml').to_return(status: 404)
    stub_request(:get, 'https://docs.example.com/')
      .to_return(status: 302, headers: { 'Location' => 'http://127.0.0.1/secret' })

    expect { described_class.new('https://docs.example.com/').perform }
      .to raise_error(Captain::Documents::SimplePageCrawlService::CrawlError)
    expect(WebMock).not_to have_requested(:get, 'http://127.0.0.1/secret')
  end

  it 'truncates page content to 15,000 characters' do
    long_text = 'word ' * 5_000
    stub_request(:get, 'https://docs.example.com/sitemap.xml').to_return(status: 404)
    stub_request(:get, 'https://docs.example.com/').to_return(body: html_page(title: 'Long', heading: 'Long', body: long_text))

    page = described_class.new('https://docs.example.com/').perform.first

    expect(page[:content].length).to be <= 15_000
    expect(page[:content]).not_to be_empty
  end

  it 'caps discovered pages at 25 including the root page' do
    locs = (1..40).map { |index| "<url><loc>https://docs.example.com/page-#{index}</loc></url>" }.join
    sitemap = "<?xml version=\"1.0\"?><urlset>#{locs}</urlset>"
    stub_request(:get, 'https://docs.example.com/sitemap.xml').to_return(body: sitemap)
    stub_request(:get, 'https://docs.example.com/').to_return(body: html_page(title: 'Home', heading: 'Home', body: 'Root'))
    (1..40).each do |index|
      stub_request(:get, "https://docs.example.com/page-#{index}")
        .to_return(body: html_page(title: "Page #{index}", heading: "Page #{index}", body: 'Content'))
    end

    pages = described_class.new('https://docs.example.com/').perform

    expect(pages.size).to eq(25)
  end
end
