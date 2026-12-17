class Captain::Stats::ResolutionFlow
  def initialize(rows:, all_by_conversation:)
    @rows = rows
    @all_by_conversation = all_by_conversation
  end

  def to_h
    {
      sankey: { nodes: flow_nodes, links: flow_links },
      handoff_distribution: distribution_payload
    }
  end

  private

  def handled
    @handled ||= @rows.select(&:handled?)
  end

  def resolved
    @resolved ||= handled.select(&:resolved_by_captain?)
  end

  def handed_off
    @handed_off ||= handled.select(&:handed_off?)
  end

  def closed_with_team
    @closed_with_team ||= handled - resolved - handed_off
  end

  def reopened
    @reopened ||= resolved.select { |row| row.reopened?(@all_by_conversation) }
  end

  def stayed_closed
    @stayed_closed ||= resolved - reopened
  end

  def reasons
    @reasons ||= handed_off.group_by { |row| reason_category(row) }
                           .map { |category, rows| { category: category, count: rows.size } }
                           .sort_by { |item| [-item[:count], item[:category]] }
  end

  def reason_category(row)
    category = row.handoff_reason_category.to_s
    ConversationOutcome::HANDOFF_REASON_CATEGORIES.include?(category) ? category : 'unclassified'
  end

  def distribution_payload
    reasons.map do |reason|
      {
        category: reason[:category],
        count: reason[:count],
        percentage: percentage(reason[:count], handed_off.size)
      }
    end
  end

  def flow_links
    links = base_links
    reasons.each do |reason|
      links << { source: 'handed_off', target: "handoff_reason_#{reason[:category]}", value: reason[:count] }
    end
    links
  end

  def base_links
    links = []
    append_link(links, 'conversations_handled', 'resolved_by_captain', resolved.size)
    append_link(links, 'conversations_handled', 'handed_off', handed_off.size)
    append_link(links, 'conversations_handled', 'closed_with_team', closed_with_team.size)
    append_link(links, 'resolved_by_captain', 'reopened_within_7_days', reopened.size)
    append_link(links, 'resolved_by_captain', 'stayed_closed', stayed_closed.size)
    links
  end

  def append_link(links, source, target, value)
    links << { source: source, target: target, value: value } if value.positive?
  end

  def flow_nodes
    flow_node_ids.map { |id| { id: id } }
  end

  def flow_node_ids
    ids = %w[
      conversations_handled resolved_by_captain handed_off closed_with_team
      reopened_within_7_days stayed_closed
    ]
    ids + reasons.map { |reason| "handoff_reason_#{reason[:category]}" }
  end

  def percentage(part, whole)
    return 0.0 if whole.to_i.zero?

    (part.to_f / whole * 100).round(1)
  end
end
