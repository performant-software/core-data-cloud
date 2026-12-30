module CoreDataConnector
  module Public
    module V1
      class UserDefinedSerializer < BaseSerializer
        def render_index(item)
          serialized = {}

          # Retrieve all of the user-defined fields on the passed item
          render_user_defined item, item.project_model.user_defined_fields, serialized

          return serialized unless options[:nested_resource].to_s.to_bool

          relationship = RelatedRecordsQuery.relationship_for(item)
          render_user_defined relationship, relationship.project_model_relationship.user_defined_fields, serialized

          serialized
        end

        def render_user_defined(item, fields, hash)
          return if fields.nil?

          fields.each do |field|
            next unless item.user_defined

            value = item.user_defined[field.uuid]
            next if value.nil?

            hash[field.uuid] = {
              label: field.column_name,
              type: field.data_type,
              value: value
            }
          end
        end
      end
    end
  end
end
