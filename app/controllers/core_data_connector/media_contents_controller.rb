module CoreDataConnector
  class MediaContentsController < ApplicationController
    # Includes
    include UploadableController
    include Http::Requestable
    include ManifestableController
    include MergeableController
    include OwnableController
    include PublishableController
    include RelatedColumnable
    include TripleEyeEffable::ResourceableController
    include UserDefinedFields::Queryable

    # Search attributes
    search_attributes :name

    protected

    def prepare_merge(item, items)
      content_url = params.dig(:media_content, :content_url)
      return if content_url.blank?

      raise ArgumentError, I18n.t('errors.media_contents.content_url') unless items.any? { |merged| merged.content_url == content_url }

      send_request(content_url, followlocation: true) do |content|
        tempfile = Tempfile.new
        tempfile.binmode
        tempfile.write(content)
        tempfile.rewind

        item.content = ActionDispatch::Http::UploadedFile.new(
          tempfile: tempfile,
          type: params[:media_content][:content_type],
          filename: params[:media_content][:name]
        )
      end

      raise ArgumentError, I18n.t('errors.http.general') if item.content.nil?
    end
  end
end
