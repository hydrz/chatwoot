class Captain::Stats::Period
  DEFAULT_RANGE_DAYS = 30
  RANGE_DAYS = { '7' => 7, '30' => 30, '90' => 90 }.freeze

  attr_reader :since, :until, :offset_seconds

  def initialize(params)
    @params = params.respond_to?(:to_h) ? params.to_h.symbolize_keys : {}
    @offset_seconds = timezone_offset_hours * 3600
    @since, @until = resolve_period
  end

  def previous_period
    duration = @until - @since
    [@since - duration, @since]
  end

  def trend_dates
    since_date = (@since + @offset_seconds).to_date
    until_date = (@until + @offset_seconds).to_date
    (since_date..until_date).to_a
  end

  def summary_period
    since_date = (@since + @offset_seconds).to_date
    until_date = (@until + @offset_seconds).to_date
    { starts_on: since_date, ends_on: until_date, label: period_label(since_date, until_date) }
  end

  def current_page
    page = @params[:page].to_i
    page.positive? ? page : 1
  end

  def metric
    @params[:metric].to_s
  end

  def reason
    @params[:reason].to_s
  end

  private

  def timezone_offset_hours
    value = Float(@params[:timezone_offset], exception: false)
    value || 0.0
  end

  def resolve_period
    since = parse_time_param(@params[:since])
    until_time = parse_time_param(@params[:until])
    return resolve_explicit_period(since, until_time) if since || until_time

    resolve_range_period(@params[:range].to_s)
  end

  def resolve_explicit_period(since, until_time)
    until_time ||= public_now
    since ||= until_time - DEFAULT_RANGE_DAYS.days
    [since, until_time]
  end

  def resolve_range_period(range)
    days = RANGE_DAYS[range]
    return [public_now - days.days, public_now] if days

    local_range_period(range)
  end

  def local_range_period(range)
    case range
    when 'this_week'
      [to_utc(local_now.beginning_of_week(:sunday)), public_now]
    when 'last_week'
      last_week_period
    when 'this_month'
      [to_utc(local_now.beginning_of_month), public_now]
    when 'last_month'
      last_month_period
    else
      [public_now - DEFAULT_RANGE_DAYS.days, public_now]
    end
  end

  def last_week_period
    start = local_now.beginning_of_week(:sunday) - 1.week
    [to_utc(start), to_utc(start.end_of_week(:sunday).end_of_day)]
  end

  def last_month_period
    start = local_now.prev_month.beginning_of_month
    [to_utc(start), to_utc(start.end_of_month.end_of_day)]
  end

  def public_now
    Time.current.utc
  end

  def local_now
    public_now + @offset_seconds
  end

  def to_utc(local_time)
    local_time.utc - @offset_seconds
  end

  def parse_time_param(value)
    return if value.blank?
    return Time.at(value.to_i).utc if value.to_s.match?(/\A\d+(?:\.\d+)?\z/)

    parsed = Time.zone.parse(value.to_s)
    parsed&.utc
  rescue ArgumentError
    nil
  end

  def period_label(since_date, until_date)
    return since_date.strftime('%B %-d, %Y') if since_date == until_date

    "#{since_date.strftime('%b %-d')} - #{until_date.strftime('%b %-d')}"
  end
end
