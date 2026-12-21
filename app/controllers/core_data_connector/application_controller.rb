module CoreDataConnector
  class ApplicationController < Api::ResourceController
    # Includes
    include JwtAuth::Authenticateable
    include ClerkAuthenticatable

    # Errors
    rescue_from ArgumentError, with: :render_bad_request

    # Actions
    skip_before_action :authenticate_request
    before_action :handle_authentication, :set_paper_trail_whodunnit

    def item_class
      "CoreDataConnector::#{controller_name.singularize.classify}".constantize
    end

    # Overrides Api::ResourceController#update to authorize the record twice: once in its current state and again
    # after the new attributes are assigned. Without the second check, a user could change the attributes that
    # determine ownership (e.g. "project_model_id" or "project_id") and move a record into a project they cannot
    # access.
    #
    # The first check runs against the stored record and asks "update?". The second runs against the assigned
    # attributes and asks "update_target?" when the policy defines it, so policies can validate the record's new
    # associations without blocking edits to records whose stored associations are no longer valid.
    #
    # The assignment, second authorization and save run in a single transaction. Assigning nested attributes can
    # write to the database immediately (e.g. replacing a has_one association destroys the existing child), so a
    # failed authorization or validation must roll those writes back, as Api::ResourceController#update does via
    # item.update.
    def update
      item = find_record(item_class)
      authorize item, policy_class: policy_class if authorization_valid?

      saved = item_class.transaction(requires_new: true) do
        item.assign_attributes(prepare_params(item))
        authorize item, update_target_query, policy_class: policy_class if authorization_valid?

        item.save || raise(ActiveRecord::Rollback)
      end

      if saved
        after_update(item)

        item = prepare_item(item)
        preloads(item)

        render json: build_show_response(item), status: :ok
      else
        render json: { errors: item.errors }, status: :bad_request
      end
    end

    def serializer_class
      "CoreDataConnector::#{"#{controller_name}_serializer".classify}".constantize
    end

    protected

    # The policy query for the authorization that runs after the new attributes are assigned.
    def update_target_query
      policy_class.method_defined?(:update_target?) ? :update_target? : :update?
    end

    def user_for_paper_trail
      current_user&.id
    end

    def info_for_paper_trail
      { request_uuid: request.uuid }
    end

    private

    def handle_authentication
      if is_clerk?
        authenticate_clerk_request
      else
        authenticate_request
      end
    end

    def log_error(error)
      Rails.logger.error (["#{self.class} - #{error.class}: #{error.message}", error.backtrace]).join("\n")
    end

    def render_bad_request(error)
      render json: { errors: [{ base: error.message }] }, status: :bad_request
    end
  end
end
