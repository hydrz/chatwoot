require 'rails_helper'

RSpec.context 'with captain auto-resolve schedule' do
  it 'registers the scheduler job in schedule.yml' do
    schedule = Sidekiq::Cron::Support.load_yaml(ERB.new(Rails.root.join('config/schedule.yml').read).result)
    entry = schedule['captain_auto_resolve_scheduler_job']

    expect(entry['class']).to eq('Captain::AutoResolveSchedulerJob')
    expect(entry['queue']).to eq('scheduled_jobs')
  end
end
