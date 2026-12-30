module CoreDataConnector
  module Public
    module V1
      module TypeableSerializer
        extend ActiveSupport::Concern

        included do
          index_attributes(:project_model_relationship_uuid) { |item, _user, options| relationship_uuid(item, options) }
          index_attributes(:project_model_relationship_inverse) { |item, _user, options| relationship_inverse(item, options) }

          protected

          def self.relationship_inverse(item, options)
            return item[:public_v1_relationship_inverse] if options[:nested_resource].to_s.to_bool

            !item.relationships.empty?
          end

          def self.relationship_uuid(item, options)
            if options[:nested_resource].to_s.to_bool
              return RelatedRecordsQuery.relationship_for(item).project_model_relationship.uuid
            end

            if !item.relationships.empty?
              item.relationships.map{ |r| r.project_model_relationship.uuid }.first
            elsif !item.related_relationships.empty?
              item.related_relationships.map { |r| r.project_model_relationship.uuid }.first
            end
          end
        end
      end
    end
  end
end