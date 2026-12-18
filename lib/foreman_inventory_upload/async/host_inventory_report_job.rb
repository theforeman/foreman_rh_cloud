module ForemanInventoryUpload
  module Async
    class HostInventoryReportJob < ::Actions::EntryAction
      def resource_locks
        :link
      end

      def plan(base_folder, organization_id, hosts_filter = "", upload = true)
        organization = Organization.find(organization_id)
        action_subject(organization)

        report_filename = if hosts_filter.present?
                            ForemanInventoryUpload.unique_facts_archive_name(organization_id, hosts_filter)
                          else
                            ForemanInventoryUpload.facts_archive_name(organization_id, hosts_filter)
                          end

        plan_self(
          base_folder: base_folder,
          organization_id: organization_id,
          hosts_filter: hosts_filter,
          upload: upload,
          report_filename: report_filename
        )

        sequence do
          plan_action(
            GenerateHostReport,
            base_folder,
            organization_id,
            hosts_filter,
            report_filename
          )
          if upload
            plan_action(
              QueueForUploadJob,
              base_folder,
              report_filename,
              organization_id
            )
          end

          if ForemanRhCloud.with_iop_smart_proxy?
            plan_action(
              CreateMissingInsightsFacets,
              organization_id
            )
          end
        end
      end

      def humanized_name
        _("Host inventory report job")
      end

      def organization
        Organization.find(input[:organization_id])
      end

      def organization_id
        input[:organization_id]
      end

      def report_file_path
        # Tasks planned before per-run filenames were introduced have no stored name.
        filename = input[:report_filename] || ForemanInventoryUpload.facts_archive_name(input[:organization_id], input[:hosts_filter])

        if input[:upload]
          # For upload tasks, check this run's own files first: uploads folder (queued),
          # generated_reports folder (failed upload). The done folder is shared between
          # runs of the same filter, so it is only a fallback once this run's file moved on.
          [
            ForemanInventoryUpload.uploads_file_path(filename),
            File.join(input[:base_folder], filename),
            ForemanInventoryUpload.done_file_path(ForemanInventoryUpload.canonical_archive_name(filename)),
          ].find { |path| File.exist?(path) }
        else
          # For generate-only tasks, only check generated_reports folder
          generated_path = File.join(input[:base_folder], filename)
          File.exist?(generated_path) ? generated_path : nil
        end
      end

      # Whether the UploadReportDirectJob scheduled by this report job completed an upload.
      # all_planned_actions is limited to this job's actions (one upload at most).
      def uploaded?
        return false unless input[:upload]
        return false unless phase == Dynflow::Action::Present

        upload_action = all_planned_actions(ForemanInventoryUpload::Async::UploadReportDirectJob).first
        ActiveModel::Type::Boolean.new.cast(upload_action&.output&.[](:uploaded))
      end

      def rescue_strategy_for_self
        Dynflow::Action::Rescue::Fail
      end
    end
  end
end
