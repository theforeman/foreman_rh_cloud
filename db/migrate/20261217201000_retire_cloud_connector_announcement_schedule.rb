class RetireCloudConnectorAnnouncementSchedule < ActiveRecord::Migration[7.0]
  TASK_CLASS = 'InsightsCloud::Async::CloudConnectorAnnounceTask'.freeze
  TEMPLATE_NAMES = [
    'Configure Cloud Connector',
    'Run a playbook downloaded from RH cloud',
  ].freeze

  def up
    JobTemplate.where(name: TEMPLATE_NAMES, default: true).find_each(&:destroy)

    ForemanTasks::RecurringLogic
      .joins(:tasks)
      .where('foreman_tasks_tasks.action = :task_class OR foreman_tasks_tasks.label = :task_class', task_class: TASK_CLASS)
      .distinct
      .find_each(&:cancel)
  end

  def down
    # The removed schedule has no replacement.
  end
end
