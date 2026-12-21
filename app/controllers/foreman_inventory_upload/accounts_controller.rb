module ForemanInventoryUpload
  class AccountsController < ::ApplicationController
    def index
      organizations = User.current.my_organizations
      labels = organizations.pluck(:id, :name)

      accounts = Hash[
        labels.map do |id, label|
          generate_task, report_action = latest_report_for(id)

          generated_status = sub_action_status(generate_task, report_action, 'GenerateHostReport')
          uploaded_status = sub_action_status(generate_task, report_action, 'UploadReportDirectJob')

          report_file_paths = ForemanInventoryUpload.report_file_paths(id)

          [
            label,
            {
              generated_status: generated_status,
              uploaded_status: uploaded_status,
              generate_task: task_json(generate_task, report_action),
              report_file_paths: report_file_paths,
              id: id,
            },
          ]
        end
      ]

      render json: {
        accounts: accounts,
      }, status: :ok
    end

    private

    def controller_permission
      'foreman_rh_cloud'
    end

    def latest_report_for(org_id)
      report_class = ForemanInventoryUpload::Async::HostInventoryReportJob
      scheduled_class = ForemanInventoryUpload::Async::GenerateAllReportsJob
      candidates = ForemanTasks::Task
                   .for_action_types([report_class.name, scheduled_class.name])
                   .joins(:links)
                   .where(foreman_tasks_links: { resource_type: 'Organization', resource_id: org_id })
                   .select_duration
                   .order('started_at DESC NULLS FIRST, foreman_tasks_tasks.id DESC')

      offset = 0
      loop do
        batch = candidates.limit(50).offset(offset).to_a
        break if batch.empty?

        batch.each do |task|
          if task[:label] == report_class.name
            next if !task.started_at && task.state == 'stopped'

            return [task, task.main_action]
          end

          # A future scheduled run is not a report attempt. The parent can also
          # be linked to an organization for which no report was planned.
          next unless task.started_at

          report_action = scheduled_reports(task).find { |action| action.input[:organization_id].to_i == org_id }
          return [task, report_action] if report_action
        end
        break if batch.size < 50

        offset += batch.size
      end
      [nil, nil]
    end

    def scheduled_reports(task)
      @scheduled_reports ||= {}
      @scheduled_reports[task.id] ||= begin
        task.main_action&.all_planned_actions(ForemanInventoryUpload::Async::HostInventoryReportJob) || []
      rescue StandardError => e
        Rails.logger.warn("Failed to get scheduled reports for task #{task.id}: #{e.message}")
        []
      end
    end

    def sub_action_status(task, report_action, action_class_name)
      return nil unless task && report_action

      if task[:label] == ForemanInventoryUpload::Async::GenerateAllReportsJob.name
        return scheduled_sub_action_status(task, report_action, action_class_name)
      end

      if action_class_name == 'UploadReportDirectJob'
        return nil unless report_action.respond_to?(:input) && report_action.input[:upload]
        return nil unless report_action.respond_to?(:uploaded?)
        return 'success' if report_action.uploaded?
        return task.state unless task.state == 'stopped'
        return 'error' if %w[error warning].include?(task.result.to_s)

        return 'unknown'
      end

      return task.state unless task.state == 'stopped'
      task.result if action_class_name == 'GenerateHostReport'
    rescue StandardError => e
      Rails.logger.warn("Failed to get sub-action status for #{action_class_name} in task #{task.id}: #{e.message}")
      nil
    end

    def scheduled_sub_action_status(task, report_action, action_class_name)
      upload = action_class_name == 'UploadReportDirectJob'
      return nil if upload && !report_action.input[:upload]
      return 'success' if upload && report_action.uploaded?

      action_class = upload ? ForemanInventoryUpload::Async::UploadReportDirectJob : ForemanInventoryUpload::Async::GenerateHostReport
      action = report_action.all_planned_actions(action_class).first
      state = action&.run_step&.state&.to_s
      return state if %w[success error].include?(state) && !upload
      return 'error' if state == 'error'
      return 'unknown' if %w[skipped skipping cancelled].include?(state) || task.state == 'stopped'

      task.state
    end

    def task_json(task, report_action)
      return nil unless task

      {
        id: task.id,
        label: task.label,
        state: task.state,
        result: task.result,
        progress: task.progress,
        started_at: task.started_at,
        ended_at: task.ended_at,
        duration: task.try(:duration)&.to_f,
        report_file_path: task_report_file_path(task, report_action),
        uploaded: task_uploaded?(task, report_action),
      }
    end

    def task_report_file_path(task, report_action)
      return nil unless task&.state == 'stopped'
      return nil unless report_action.respond_to?(:report_file_path)

      report_action.report_file_path
    rescue StandardError => e
      Rails.logger.warn("Failed to get report file path for task #{task.id}: #{e.message}")
      nil
    end

    def task_uploaded?(task, report_action)
      return false unless task && report_action.respond_to?(:uploaded?)

      # Use the recorded upload completion, not the parent task's result or files.
      !!report_action.uploaded?
    rescue StandardError => e
      Rails.logger.warn("Failed to determine upload status for task #{task.id}: #{e.message}")
      false
    end
  end
end
