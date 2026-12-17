class CreateCaptainMcpToolCalls < ActiveRecord::Migration[7.2]
  def change
    create_table :captain_mcp_tool_calls do |t|
      t.bigint :account_id, null: false
      t.bigint :assistant_id
      t.bigint :mcp_server_id, null: false
      t.bigint :mcp_tool_id
      t.bigint :agent_session_id
      t.bigint :conversation_id
      t.string :name, null: false
      t.jsonb :arguments, null: false, default: {}
      t.text :result
      t.string :status, null: false, default: 'completed'
      t.text :error
      t.integer :duration_ms
      t.timestamps
      t.index [:account_id, :created_at]
      t.index [:mcp_server_id, :created_at]
      t.index [:mcp_tool_id]
      t.index [:agent_session_id]
    end
  end
end
