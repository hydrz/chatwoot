require 'rails_helper'

RSpec.context 'with captain document sync schedule' do
  it 'registers the daily document sync scheduler job in schedule.yml' do
    schedule = Sidekiq::Cron::Support.load_yaml(ERB.new(Rails.root.join('config/schedule.yml').read).result)
    entry = schedule['captain_document_sync_scheduler_job']

    expect(entry['class']).to eq('Captain::DocumentSyncSchedulerJob')
    expect(entry['queue']).to eq('scheduled_jobs')
    expect(entry['cron']).to eq('0 3 * * *')
  end
end
