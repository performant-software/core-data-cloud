require_relative 'base'

module Typesense
  class Reconcile < Base
    attr_reader :client, :collection_name, :project

    def create
      client.collections.create(schema)
    end

    def delete
      client.collections[collection_name].delete
    end

    def index(options)
      collection = client.collections[collection_name]
      project_id = options[:project_id]

      skipped = [
        CoreDataConnector::Event,
        CoreDataConnector::Instance,
        CoreDataConnector::Item,
        CoreDataConnector::Organization,
        CoreDataConnector::Person,
        CoreDataConnector::Place,
        CoreDataConnector::Taxonomy,
        CoreDataConnector::Work
      ].sum { |klass| index_model_class(klass, project_id, collection) }

      Rails.logger.warn("Reconcile indexing skipped #{skipped} record(s)") if skipped.positive?
    end

    protected

    def schema
      {
        name: collection_name,
        enable_nested_fields: false,
        fields: [{
          name: '.*',
          type: 'auto'
        }]
      }
    end

    private

    def index_model_class(klass, project_id, collection)
      skipped = 0

      klass.for_reconcile(project_id) do |records|
        documents = records.filter_map do |record|
          begin
            record.to_reconcile_json
          rescue StandardError => error
            skipped += 1
            Rails.logger.error(
              (["Skipping #{record.class} id=#{record.id} - #{error.class}: #{error.message}"] + error.backtrace.to_a).join("\n")
            )
            nil
          end
        end
        collection.documents.import(documents, action: 'emplace') if documents.any?
      end

      skipped
    end
  end
end