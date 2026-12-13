# frozen_string_literal: true

module Sprints
  class SyncService
    PAST_SPRINT_SQL = "milestones.title = to_char(milestones.start_date, 'IY.IW') " \
      "AND milestones.due_date = milestones.start_date + 6 AND milestones.due_date < ?"

    def initialize(parent)
      @parent = parent
      @target_milestones = {}
    end

    def execute
      return unless ::Gitlab::Sprint.enabled?

      rename_default_boards
      create_milestones
      carry_over_open_issues
    end

    private

    attr_reader :parent

    def group?
      parent.is_a?(Group)
    end

    def project_ids
      group? ? parent.all_project_ids : [parent.id]
    end

    def group_ids
      group? ? parent.self_and_descendant_ids : []
    end

    def create_milestones
      sprints = ::Gitlab::Sprint.upcoming
      existing = Milestone.for_projects_and_groups(project_ids, group_ids)
        .with_title(sprints.map(&:title))
        .pluck(:title)
        .to_set

      sprints.reject { |sprint| existing.include?(sprint.title) }.each do |sprint|
        parent.milestones.create(title: sprint.title, start_date: sprint.start_date, due_date: sprint.due_date)
      end
    end

    def rename_default_boards
      boards = Board.where(project_id: project_ids)
      boards = boards.or(Board.where(group_id: group_ids)) if group?

      boards.where(name: ::Gitlab::Sprint::DEFAULT_BOARD_NAME).find_each do |board|
        ::Boards::AddLabelColumnsService.new(board).execute
        board.update_column(:name, ::Gitlab::Sprint::BOARD_NAME)
      end
    end

    def carry_over_open_issues
      current = ::Gitlab::Sprint.current

      Issue.opened
        .where(project_id: project_ids)
        .joins(:milestone)
        .where(PAST_SPRINT_SQL, current.start_date)
        .find_each { |issue| carry_over(issue, current.title) }
    end

    def carry_over(issue, title)
      target = target_milestone(issue.project, title)
      return unless target

      previous = issue.milestone
      bot = ::Users::Internal.in_organization(issue.project.organization_id).admin_bot
      return unless issue.update(milestone: target, updated_by: bot)

      ::ResourceEvents::ChangeMilestoneService.new(issue, bot, old_milestone: previous).execute

      [previous, target].each { |milestone| ::Milestones::IssuesCountService.new(milestone).delete_cache }
    end

    def target_milestone(project, title)
      @target_milestones[project.id] ||= Milestone
        .for_projects_and_groups([project.id], project.group&.self_and_ancestors_ids)
        .find_by(title: title)
    end
  end
end
