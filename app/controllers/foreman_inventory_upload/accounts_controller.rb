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

      best = nil
      best_time = nil
      waiting = nil
      offset = 0
      loop do
        batch = candidates.limit(50).offset(offset).to_a
        break if batch.empty?

        batch.each do |task|
          if task[:label] == report_class.name
            next if !task.started_at && task.state == 'stopped'

            time = task.started_at || Time.current
            if best_time.nil? || time > best_time
              best = [task, task.main_action]
              best_time = time
            end
            next
          end

          # A parent cannot start a report after it has ended. Avoid loading
          # older plans that cannot be more recent than the selected report.
          next unless task.started_at
          next if best_time && task.ended_at && task.ended_at < best_time

          report = scheduled_reports(task).find { |action| action.input[:organization_id].to_i == org_id }
          next unless report

          time = report_generation_step(report)&.started_at
          if time && (best_time.nil? || time > best_time)
            best = [task, report]
            best_time = time
          elsif time.nil?
            waiting ||= [task, report]
          end
        end
        break if batch.size < 50

        offset += batch.size
      end
      best || waiting || [nil, nil]
    end

    def scheduled_reports(task)
      @scheduled_reports ||= {}
      @scheduled_reports[task.id] ||= begin
        # main_action normally suppresses execution-plan loading errors.
        raise "Execution plan unavailable for task #{task.id}" unless task.execution_plan(false)

        action = task.main_action
        raise "Main action unavailable for task #{task.id}" unless action

        action.all_planned_actions(ForemanInventoryUpload::Async::HostInventoryReportJob)
      rescue StandardError => e
        Rails.logger.warn("Failed to get scheduled reports for task #{task.id}: #{e.message}")
        raise
      end
    end

    def report_generation_step(report_action)
      report_action.all_planned_actions(ForemanInventoryUpload::Async::GenerateHostReport).first&.run_step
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
      return 'unknown' if (upload && state == 'success') || %w[skipped skipping cancelled].include?(state) || task.state == 'stopped'

      task.state
    end

    def task_json(task, report_action)
      return nil unless task

      details = {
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
      if task[:label] == ForemanInventoryUpload::Async::GenerateAllReportsJob.name
        details.merge!(scheduled_report_details(task, report_action))
        details[:parent_task_active] = %w[running paused].include?(task.state)
      end
      details
    end

    def scheduled_report_details(task, report_action)
      steps = report_action.all_planned_actions.filter_map(&:run_step)
      states = steps.map { |step| step.state.to_s }
      generation = report_generation_step(report_action)
      started_at = generation&.started_at
      completed = steps.any? && (states - %w[success skipped cancelled]).empty?
      failed = states.include?('error')
      finished = completed || failed || task.state == 'stopped'
      state = if finished
                'stopped'
              elsif task.state == 'paused'
                'paused'
              else
                'running'
              end
      result = if failed
                 'error'
               elsif completed && generation&.state.to_s == 'success' && states.all? { |step_state| step_state == 'success' }
                 'success'
               elsif finished
                 'unknown'
               else
                 'pending'
               end
      ended_at = finished ? steps.filter_map(&:ended_at).max : nil
      duration = started_at ? ((ended_at || Time.current) - started_at).to_f : nil
      progress = steps.empty? ? 0 : steps.sum { |step| step.progress_done.to_f } / steps.size
      { state: state, result: result, progress: progress, started_at: started_at, ended_at: ended_at, duration: duration }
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
