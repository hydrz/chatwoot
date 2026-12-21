class AddProviderConnectionToChannelWhatsapp < ActiveRecord::Migration[7.1]
  def change
    add_column :channel_whatsapp, :provider_connection, :jsonb, default: {}, null: false
    change_column_null :channel_whatsapp, :phone_number, true
  end
end
