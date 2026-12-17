require 'rails_helper'
require 'resolv'

RSpec.describe Captain::Tools::CustomHttpTool, type: :model do
  let(:account) { create(:account) }
  let(:assistant) { create(:captain_assistant, account: account) }
  let(:tool_record) do
    create(
      :captain_custom_tool,
      account: account,
      assistant: assistant,
      title: 'Order Lookup',
      slug: 'custom_order_lookup',
      endpoint_url: 'https://api.example.com/orders',
      http_method: 'GET',
      auth_type: 'bearer',
      auth_config: { 'token' => 'secret-token' },
      param_schema: [
        { 'name' => 'order_id', 'type' => 'string', 'description' => 'The order ID', 'required' => true }
      ]
    )
  end

  before do
    allow(Resolv).to receive(:getaddresses).and_return(['93.184.216.34'])
  end

  it 'builds parameters from param_schema' do
    tool = described_class.new(tool_record)

    expect(tool.name).to eq('custom_order_lookup')
    expect(tool.parameters_schema.fetch('properties').fetch('order_id')).to include('type' => 'string')
    expect(tool.parameters_schema.fetch('required')).to eq(['order_id'])
  end

  it 'calls the endpoint with parameters and auth headers and returns the response' do
    stub = stub_request(:get, 'https://api.example.com/orders')
           .with(query: { 'order_id' => 'A-1' }, headers: { 'Authorization' => 'Bearer secret-token' })
           .to_return(status: 200, body: '{"status":"shipped"}')
    tool = described_class.new(tool_record)

    result = tool.execute(order_id: 'A-1')

    expect(result).to include('shipped')
    expect(stub).to have_been_requested
  end

  it 'renders request and response templates' do
    tool_record.update!(
      http_method: 'POST',
      request_template: '{ "order_id": "{{ order_id }}", "source": "chatwoot" }',
      response_template: 'Order status: {{ response.status }}'
    )
    stub = stub_request(:post, 'https://api.example.com/orders')
           .with do |request|
             JSON.parse(request.body) == { 'order_id' => '123', 'source' => 'chatwoot' }
           end
           .to_return(status: 200, body: '{"status":"shipped"}')
    tool = described_class.new(tool_record)

    result = tool.execute(order_id: '123')

    expect(result).to eq('Order status: shipped')
    expect(stub).to have_been_requested
  end

  it 'turns request failures into a tool result' do
    stub_request(:get, 'https://api.example.com/orders')
      .with(query: { 'order_id' => 'A-1' })
      .to_timeout
    tool = described_class.new(tool_record)

    expect(tool.execute(order_id: 'A-1')).to include('Custom tool error')
  end
end
