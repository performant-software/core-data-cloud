module CoreDataConnector
  # Wraps Api::Uploadable to authorize each uploaded record. Api::Uploadable#upload creates records without calling
  # the policy, which would allow any authenticated user to create records in any project.
  module UploadableController
    extend ActiveSupport::Concern

    included do
      include Api::Uploadable

      # Api::Uploadable defines "upload" on the including class, so it must be redefined here, after it is included.
      def upload
        render json: { errors: ['Uploadable contents required'] }, status: 400 and return unless params[controller_name.to_sym]

        items = upload_params.map { |attributes| item_class.new(attributes) }
        items.each { |item| authorize item, :create?, policy_class: policy_class } if authorization_valid?

        errors = []

        begin
          item_class.transaction do
            items.each(&:save)
            errors = items.map(&:errors).delete_if(&:empty?)
          end
        rescue ActiveRecord::RecordInvalid => exception
          errors = [exception]
        end

        if errors.empty?
          serializer = serializer_class.new
          render json: { controller_name.to_sym => serializer.render_index(items) }, status: :ok
        else
          render json: { errors: errors }, status: 422
        end
      end
    end
  end
end
