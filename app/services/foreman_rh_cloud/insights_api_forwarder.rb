require 'rest-client'

module ForemanRhCloud
  class InsightsApiForwarder
    include ForemanRhCloud::CertAuth

    class UnsupportedOperationError < StandardError
    end

    # Permission mapping for API paths:
    #
    # Foreman Permission   | Paths
    # ---------------------|--------------------------------------------------
    # view_compliance      | GET /api/inventory/v1/hosts(/*)
    # view_compliance      | GET /api/inventory/v1/system_profile(/*)
    # view_compliance      | GET /api/compliance/v2/systems
    # view_compliance      | GET /api/compliance/v2/systems/{system_id}
    # view_compliance      | GET /api/compliance/v2/systems/os_versions
    # view_compliance      | GET /api/compliance/v2/systems/{system_id}/policies
    # view_compliance      | GET /api/compliance/v2/systems/{system_id}/reports
    # view_compliance      | GET /api/compliance/v2/reports/{report_id}/systems
    # view_compliance      | GET /api/compliance/v2/reports/{report_id}/systems/{system_id}
    # view_compliance      | GET /api/compliance/v2/reports/{report_id}/systems/os_versions
    # view_compliance      | GET /api/compliance/v2/policies/{policy_id}/systems/os_versions
    # view_compliance      | GET /api/compliance/v2/*
    # edit_compliance      | POST /api/compliance/v2/policies
    # edit_compliance      | DELETE /api/compliance/v2/policies/{policy_id}
    # edit_compliance      | PATCH /api/compliance/v2/policies/{policy_id}
    # edit_compliance      | POST /api/compliance/v2/policies/{policy_id}/systems
    # edit_compliance      | DELETE /api/compliance/v2/policies/{policy_id}/systems/{system_id}
    # edit_compliance      | PATCH /api/compliance/v2/policies/{policy_id}/systems/{system_id}
    # edit_compliance      | POST /api/compliance/v2/policies/{policy_id}/tailorings
    # edit_compliance      | PATCH /api/compliance/v2/policies/{policy_id}/tailorings/{tailoring_id}
    # edit_compliance      | POST /api/compliance/v2/policies/{policy_id}/tailorings/{tailoring_id}/rules
    # edit_compliance      | DELETE /api/compliance/v2/policies/{policy_id}/tailorings/{tailoring_id}/rules/{rule_id}
    # edit_compliance      | PATCH /api/compliance/v2/policies/{policy_id}/tailorings/{tailoring_id}/rules/{rule_id}
    # edit_compliance      | DELETE /api/compliance/v2/reports/{report_id}
    #
    # view_vulnerability   | GET /api/inventory/v1/hosts(/*)
    # view_vulnerability   | GET /api/inventory/v1/system_profile(/*)
    # view_vulnerability   | GET /api/vulnerability/v1/*
    #                      | POST /api/vulnerability/v1/vulnerabilities/cves
    # edit_vulnerability   | PATCH /api/vulnerability/v1/status
    # edit_vulnerability   | PATCH /api/vulnerability/v1/cves/status
    #                      | PATCH /api/vulnerability/v1/cves/business_risk
    # edit_vulnerability   | PATCH /api/vulnerability/v1/systems/opt_out
    #                      | PATCH /api/vulnerability/v1/feature/cves_without_errata
    #
    # view_advisor         | GET /api/insights/v1/*
    # edit_advisor         | POST /api/insights/v1/ack/
    #                      | PUT /api/insights/v1/ack/{rule_id}/
    #                      | DELETE /api/insights/v1/ack/{rule_id}/
    #                      | POST /api/insights/v1/hostack/
    #                      | PUT /api/insights/v1/hostack/{id}/
    #                      | DELETE /api/insights/v1/hostack/{id}/
    #                      | POST /api/insights/v1/rule/{rule_id}/ack_hosts/
    #                      | POST /api/insights/v1/rule/{rule_id}/unack_hosts/
    #
    # view_roadmap         | GET /api/roadmap/v1/* except the /hosts paths below
    # view_roadmap         | GET /api/roadmap/v2/*
    #                      | POST /api/roadmap/v1/relevant/lifecycle/app-streams/hosts
    #                      | POST /api/roadmap/v1/relevant/lifecycle/rhel/hosts
    #                      | POST /api/roadmap/v1/relevant/upcoming-changes/hosts
    #                      | The three /hosts paths are POST only. Their pattern has
    #                      | the longer source, so it wins in resolve_pattern and a
    #                      | GET to them is refused rather than falling through to
    #                      | the generic v[12] rule.
    #
    SCOPED_REQUESTS = [
      # Inventory hosts - shared dependency;
      #                 - requires view_advisor, view_compliance, or view_vulnerability for GET
      {
        test: %r{\Aapi/inventory/v1/hosts(/.*)?\z},
        tag_name: :tags,
        permissions: {
          'GET' => [:view_advisor, :view_compliance, :view_vulnerability],
        },
      },
      # Inventory system_profile - shared dependency (e.g. OS version filter);
      #                          - requires view_advisor, view_compliance, or view_vulnerability for GET
      {
        test: %r{\Aapi/inventory/v1/system_profile(/.*)?\z},
        tag_name: :tags,
        permissions: {
          'GET' => [:view_advisor, :view_compliance, :view_vulnerability],
        },
      },
      # Policies - requires view_compliance for GET, edit_compliance for POST/DELETE/PATCH
      {
        test: %r{\Aapi/compliance/v2/policies(/[^/]*)?\z},
        permissions: {
          'GET' => :view_compliance,
          'POST' => :edit_compliance,
          'DELETE' => :edit_compliance,
          'PATCH' => :edit_compliance,
        },
      },
      # System and policies assigned to them - requires view_compliance for GET, edit_compliance for POST/DELETE/PATCH
      {
        test: %r{\Aapi/compliance/v2/policies/[^/]+/systems(/[^/]*)?\z},
        tag_name: :tags,
        permissions: {
          'GET' => :view_compliance,
          'POST' => :edit_compliance,
          'DELETE' => :edit_compliance,
          'PATCH' => :edit_compliance,
        },
      },
      # Tailorings of assigned policies - requires view_compliance for GET, edit_compliance for POST/PATCH
      {
        test: %r{\Aapi/compliance/v2/policies/[^/]+/tailorings(/[^/]*)?\z},
        permissions: {
          'GET' => :view_compliance,
          'POST' => :edit_compliance,
          'PATCH' => :edit_compliance,
        },
      },
      # Rules of Tailorings - requires view_compliance for GET, edit_compliance for POST/DELETE/PATCH
      {
        test: %r{\Aapi/compliance/v2/policies/[^/]+/tailorings/[^/]+/rules(/[^/]*)?\z},
        permissions: {
          'GET' => :view_compliance,
          'POST' => :edit_compliance,
          'DELETE' => :edit_compliance,
          'PATCH' => :edit_compliance,
        },
      },
      # Compliance Reports - requires view_compliance for GET, edit_compliance for DELETE
      {
        test: %r{\Aapi/compliance/v2/reports(/[^/]*)?\z},
        permissions: {
          'GET' => :view_compliance,
          'DELETE' => :edit_compliance,
        },
      },
      # Systems assigned to a report - requires view_compliance for GET
      {
        test: %r{\Aapi/compliance/v2/reports/[^/]+/systems\z},
        tag_name: :tags,
        permissions: {
          'GET' => :view_compliance,
        },
      },
      # Individual system in a report - requires view_compliance for GET
      {
        test: %r{\Aapi/compliance/v2/reports/[^/]+/systems/[^/]+\z},
        tag_name: :tags,
        permissions: {
          'GET' => :view_compliance,
        },
      },
      # OS versions for systems in a report - requires view_compliance for GET
      {
        test: %r{\Aapi/compliance/v2/reports/[^/]+/systems/os_versions\z},
        tag_name: :tags,
        permissions: {
          'GET' => :view_compliance,
        },
      },
      # OS versions for systems in a policy - requires view_compliance for GET
      {
        test: %r{\Aapi/compliance/v2/policies/[^/]+/systems/os_versions\z},
        tag_name: :tags,
        permissions: {
          'GET' => :view_compliance,
        },
      },
      # Compliance Systems list - requires view_compliance for GET
      {
        test: %r{\Aapi/compliance/v2/systems\z},
        tag_name: :tags,
        permissions: {
          'GET' => :view_compliance,
        },
      },
      # Individual compliance system - requires view_compliance for GET
      {
        test: %r{\Aapi/compliance/v2/systems/[^/]+\z},
        tag_name: :tags,
        permissions: {
          'GET' => :view_compliance,
        },
      },
      # OS versions for all systems - requires view_compliance for GET
      {
        test: %r{\Aapi/compliance/v2/systems/os_versions\z},
        tag_name: :tags,
        permissions: {
          'GET' => :view_compliance,
        },
      },
      # Policies for a specific system - requires view_compliance for GET
      {
        test: %r{\Aapi/compliance/v2/systems/[^/]+/policies\z},
        tag_name: :tags,
        permissions: {
          'GET' => :view_compliance,
        },
      },
      # Reports for a specific system - requires view_compliance for GET
      {
        test: %r{\Aapi/compliance/v2/systems/[^/]+/reports\z},
        tag_name: :tags,
        permissions: {
          'GET' => :view_compliance,
        },
      },
      # Test results for a report - requires view_compliance for GET
      {
        test: %r{\Aapi/compliance/v2/reports/[^/]+/test_results\z},
        tag_name: :tags,
        permissions: {
          'GET' => :view_compliance,
        },
      },
      # Individual test result in a report - requires view_compliance for GET
      {
        test: %r{\Aapi/compliance/v2/reports/[^/]+/test_results/[^/]+\z},
        tag_name: :tags,
        permissions: {
          'GET' => :view_compliance,
        },
      },
      # Other compliance endpoints - GET requires view_compliance
      {
        test: %r{\Aapi/compliance/v2/.*},
        permissions: {
          'GET' => :view_compliance,
        },
      },
      # Vulnerability CVEs list and IDs - GET/POST require view_vulnerability
      {
        test: %r{\Aapi/vulnerability/v1/vulnerabilities/cves(/ids)?\z},
        tag_name: :tags,
        permissions: {
          'GET' => :view_vulnerability,
          'POST' => :view_vulnerability,
        },
      },
      # Vulnerability status - GET requires view_vulnerability, PATCH requires edit_vulnerability
      # Note: GET /status does not support tags parameter per OpenAPI spec
      {
        test: %r{\Aapi/vulnerability/v1/status\z},
        permissions: {
          'GET' => :view_vulnerability,
          'PATCH' => :edit_vulnerability,
        },
      },
      # CVE status - PATCH requires edit_vulnerability (no GET endpoint)
      {
        test: %r{\Aapi/vulnerability/v1/cves/status\z},
        permissions: {
          'PATCH' => :edit_vulnerability,
        },
      },
      # CVE business risk - PATCH requires edit_vulnerability (no GET endpoint)
      {
        test: %r{\Aapi/vulnerability/v1/cves/business_risk\z},
        permissions: {
          'PATCH' => :edit_vulnerability,
        },
      },
      # Systems opt out - PATCH requires edit_vulnerability (no GET endpoint)
      {
        test: %r{\Aapi/vulnerability/v1/systems/opt_out\z},
        permissions: {
          'PATCH' => :edit_vulnerability,
        },
      },
      # Endpoints without tags support (per OpenAPI spec) - still require view_vulnerability for GET
      {
        test: %r{\Aapi/vulnerability/v1/(apistatus|version|business_risk|announcement)\z},
        permissions: {
          'GET' => :view_vulnerability,
        },
      },
      {
        test: %r{\Aapi/vulnerability/v1/cves/[^/]+\z},
        permissions: {
          'GET' => :view_vulnerability,
        },
      },
      {
        test: %r{\Aapi/vulnerability/v1/(playbooks|report)/},
        permissions: {
          'GET' => :view_vulnerability,
        },
      },
      # CVEs without errata feature flag - no tags support (per OpenAPI spec)
      {
        test: %r{\Aapi/vulnerability/v1/feature/cves_without_errata\z},
        permissions: {
          'GET' => :view_vulnerability,
          'PATCH' => :edit_vulnerability,
        },
      },
      # Other vulnerability endpoints - GET requires view_vulnerability (with tags support)
      {
        test: %r{\Aapi/vulnerability/v1/.*},
        tag_name: :tags,
        permissions: {
          'GET' => :view_vulnerability,
        },
      },
      # Advisor ack endpoints - GET requires view_advisor, POST/PUT/DELETE require edit_advisor
      {
        test: %r{\Aapi/insights/v1/ack(/[^/]*)?/?\z},
        tag_name: :tags,
        permissions: {
          'GET' => :view_advisor,
          'POST' => :edit_advisor,
          'PUT' => :edit_advisor,
          'DELETE' => :edit_advisor,
        },
      },
      # Advisor hostack endpoints - GET requires view_advisor, POST/PUT/DELETE require edit_advisor
      {
        test: %r{\Aapi/insights/v1/hostack(/[^/]*)?/?\z},
        tag_name: :tags,
        permissions: {
          'GET' => :view_advisor,
          'POST' => :edit_advisor,
          'PUT' => :edit_advisor,
          'DELETE' => :edit_advisor,
        },
      },
      # Advisor rule ack_hosts - POST requires edit_advisor
      {
        test: %r{\Aapi/insights/v1/rule/[^/]+/ack_hosts\z},
        tag_name: :tags,
        permissions: {
          'POST' => :edit_advisor,
        },
      },
      # Advisor rule unack_hosts - POST requires edit_advisor
      {
        test: %r{\Aapi/insights/v1/rule/[^/]+/unack_hosts\z},
        tag_name: :tags,
        permissions: {
          'POST' => :edit_advisor,
        },
      },
      # Other Advisor/Insights endpoints - GET requires view_advisor
      {
        test: %r{\Aapi/insights/v1/.*},
        tag_name: :tags,
        permissions: {
          'GET' => :view_advisor,
        },
      },
      # Insights Planning relevant-host lookups - POST carries a host_ids filter body
      # and performs no writes, so it requires view_roadmap rather than an edit permission.
      {
        test: %r{\Aapi/roadmap/v1/relevant/(lifecycle/(app-streams|rhel)|upcoming-changes)/hosts\z},
        permissions: {
          'POST' => :view_roadmap,
        },
      },
      # Other Insights Planning endpoints - GET requires view_roadmap.
      # Anchored on the versioned prefixes so that the internal-only /api/roadmap/admin/*
      # routes stay unmapped and are refused by the deny-by-default branch.
      #
      # KNOWN LIMITATION. No tag_name is set, because the Insights Planning API exposes
      # no tags query parameter and a forwarded tags filter would be silently dropped.
      # The organization is still enforced, through the X-Org-Id header that CertAuth
      # sends and the gateway folds into the identity. What is not enforced is the rest
      # of what TagsAuth#allowed_hosts carries: the Foreman location, and per-user host
      # authorization for a user whose role restricts them to a subset of the org. The
      # host_ids body on the POST paths above is likewise forwarded without validation.
      # A view_roadmap user can therefore read planning data for hosts in their own
      # organization that they cannot otherwise see. Closing this needs a host or tag
      # filter on the Insights Planning API, which is tracked separately.
      {
        test: %r{\Aapi/roadmap/v[12]/.*},
        permissions: {
          'GET' => :view_roadmap,
        },
      },
    ].freeze

    # Already resolved into organization/location by Foreman's taxonomy resolution; re-forwarding them breaks strict downstream specs (e.g. Vulnerability Engine Manager).
    FOREMAN_TAXONOMY_PARAMS = %w[organization_id location_id].freeze

    # Path segments that change which resource a path refers to once resolved.
    DOT_SEGMENTS = ['.', '..'].freeze

    # Upper bound on percent-decoding passes applied before a path is judged.
    MAX_DECODE_PASSES = 8

    def forward_request(original_request, path, controller_name, user, organization, location)
      http_method = original_request.request_method
      pattern = resolve_pattern(path)
      permissions = pattern&.dig(:permissions, http_method)

      # Deny-by-default: reject if no matching pattern or no permission mapping for this HTTP method
      if Array(permissions).empty?
        raise UnsupportedOperationError.new(N_("This operation is not supported"))
      end

      # Check user has the required permission(s)
      if Array(permissions).none? { |p| user&.can?(p) }
        logger.warn("User #{user&.login || 'anonymous'} lacks permissions #{Array(permissions).join(', ')} for #{http_method} #{path}")
        raise ::Foreman::PermissionMissingException.new(N_("You do not have permission to perform this action"))
      end

      TagsAuth.new(user, organization, location, logger).update_tag if scope_request?(original_request, path)

      forward_params = prepare_forward_params(original_request, path, user: user, organization: organization, location: location).to_a
      logger.debug("Request parameters for UI request: #{forward_params}")

      forward_payload = prepare_forward_payload(original_request, controller_name)

      logger.debug("User agent for UI is: #{http_user_agent(original_request)}")

      request_opts = prepare_request_opts(original_request, path, forward_payload, forward_params)

      request_opts[:organization] = organization

      logger.debug("Sending request to: #{request_opts[:url]}")

      execute_cloud_request(request_opts)
    end

    def forward_public_request(original_request, path)
      request_opts = {
        method: original_request.method,
        url: "#{InsightsCloud.ui_base_url}/#{path}",
        headers: { user_agent: http_user_agent(original_request) },
        organization: nil,
      }

      execute_cloud_request(request_opts)
    end

    def prepare_tags(user, organization, location, tag_name)
      [
        TagsAuth.auth_tag_for(user, organization, location),
      ].map { |tag_value| [tag_name, tag_value] }
    end

    def prepare_request_opts(original_request, path, forward_payload, forward_params)
      base_params = {
        method: original_request.method,
        payload: forward_payload,
        headers: original_headers(original_request).merge(
          {
            params: RestClient::ParamsArray.new(forward_params),
            user_agent: http_user_agent(original_request),
            content_type: original_request.media_type.presence || original_request.format.to_s,
          }
        ),
      }
      params = path_params(path)

      base_params.merge(params)
    end

    def prepare_forward_payload(original_request, controller_name)
      forward_payload = original_request.request_parameters[controller_name]

      forward_payload = original_request.raw_post.clone if (original_request.post? || original_request.patch?) && original_request.raw_post
      forward_payload = original_request.body.read if original_request.put?

      forward_payload = original_request.params.slice(:file, :metadata) if original_request.params[:file]

      # fix rails behaviour for http PATCH:
      forward_payload = forward_payload.to_json if original_request.format.json? && original_request.patch? && forward_payload && !forward_payload.is_a?(String)
      forward_payload
    end

    def prepare_forward_params(original_request, path, user:, organization:, location:)
      forward_params = original_request.query_parameters.except(*FOREMAN_TAXONOMY_PARAMS).to_a

      tag_name = scope_request?(original_request, path)
      forward_params += prepare_tags(user, organization, location, tag_name) if tag_name

      forward_params
    end

    def path_params(path)
      {
        url: "#{InsightsCloud.ui_base_url}/#{path}",
      }
    end

    def original_headers(original_request)
      headers = {
        if_none_match: original_request.if_none_match,
        if_modified_since: original_request.if_modified_since,
      }.compact

      logger.debug("Sending headers: #{headers}")
      headers
    end

    def scope_request?(original_request, path)
      return nil unless original_request.get?

      resolve_pattern(path)&.dig(:tag_name)
    end

    def core_app_name
      BranchInfo.new.core_app_name
    end

    def core_app_version
      BranchInfo.new.core_app_version
    end

    def http_user_agent(original_request)
      "#{core_app_name}/#{core_app_version};#{ForemanRhCloud::Engine.engine_name}/#{ForemanRhCloud::VERSION};#{original_request.env['HTTP_USER_AGENT']}"
    end

    def logger
      Foreman::Logging.logger('app')
    end

    # A legitimate Insights API path never contains a dot segment or a control
    # character, and both defeat pattern matching: a dot segment because a gateway
    # may resolve it after this class has matched, a control character because a
    # stray newline moves where an anchor applies.
    #
    # The path is decoded as a whole, and repeatedly, before being split. Decoding
    # one segment at a time is not enough, because an encoded slash such as
    # "..%2fadmin" keeps the dot segment inside what looks like a single segment,
    # and a double encoding such as "%252e%252e" needs more than one pass. A path
    # that will not settle is treated as unsafe rather than guessed at.
    # @param path [String] The request path
    # @return [Boolean] true when the path must not be matched or forwarded
    def traversable_path?(path)
      decoded = fully_decoded_path(path)
      return true if decoded.nil?
      return true if decoded.match?(/[[:cntrl:]]/)

      decoded.split('/').any? { |segment| DOT_SEGMENTS.include?(segment) }
    end

    # Percent-decoding shortens the string on every pass that changes it, so this
    # settles well inside the cap for any real path.
    # @param path [String] The request path
    # @return [String, nil] the decoded path, or nil if it cannot be decoded or
    #   does not settle within MAX_DECODE_PASSES
    def fully_decoded_path(path)
      decoded = path
      MAX_DECODE_PASSES.times do
        candidate = Rack::Utils.unescape_path(decoded)
        return decoded if candidate == decoded

        decoded = candidate
      end
      nil
    rescue ArgumentError
      nil
    end

    # Resolves the most specific SCOPED_REQUESTS pattern matching the given path.
    # When multiple patterns match, chooses the one with the longest regex source
    # as a proxy for specificity. Paths that cannot be matched safely are refused
    # here rather than in the callers, so that scope_request? and
    # required_permission_for cannot be made to disagree with forward_request.
    # @param path [String] The request path
    # @return [Hash, nil] The matching pattern hash, or nil if no pattern matches
    def resolve_pattern(path)
      return nil if traversable_path?(path)

      normalized = path.chomp('/')
      matching = SCOPED_REQUESTS.select { |pattern| pattern[:test].match?(normalized) }
      return nil if matching.empty?

      matching.max_by { |pattern| pattern[:test].source.length }
    end

    # Returns the required permission for the given path and HTTP method.
    # @param path [String] The request path
    # @param http_method [String] The HTTP method (GET, POST, etc.)
    # @return [Symbol, Array<Symbol>] The required permission(s)
    # @return [nil] No matching pattern or method not listed in the pattern's permissions
    def required_permission_for(path, http_method)
      resolve_pattern(path)&.dig(:permissions, http_method)
    end
  end
end
