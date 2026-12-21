class SuperAdmin::WhatsappGatewayController < SuperAdmin::ApplicationController
  def index
    @configured = Whatsapp::Gateway::Client.configured?
    return unless @configured

    client = Whatsapp::Gateway::Client.new
    load_health(client)
    load_instances(client)
  end

  private

  def load_health(client)
    @health = client.health
    @online = true
    @version = @health['version'] if @health.is_a?(Hash)
  rescue Whatsapp::Gateway::ClientError => e
    @online = false
    @health_error = e.message
  end

  def load_instances(client)
    @instances = normalize_instances(client.fetch_instances)
  rescue Whatsapp::Gateway::ClientError => e
    @instances_error = e.message
  end

  def normalize_instances(payload)
    items = if payload.is_a?(Array)
              payload
            elsif payload.is_a?(Hash)
              Array(payload['instances'] || payload['data'])
            else
              []
            end
    items.select { |item| item.is_a?(Hash) }
  end
end
