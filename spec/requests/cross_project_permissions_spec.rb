require 'rails_helper'

module CoreDataConnector
  # Regression specs for cross-project authorization. Alice owns project A and Bob owns project B; neither is a
  # member of the other's project.
  RSpec.describe 'Cross-project permissions', type: :request do
    let(:alice) { create_user }
    let(:bob) { create_user }

    let(:project_a) { create_project(owner: alice, name: 'Project A') }
    let(:project_b) { create_project(owner: bob, name: 'Project B') }

    let(:places_a) { create_project_model(project_a) }
    let(:places_b) { create_project_model(project_b) }

    let(:place_a) { create_place(places_a, name: 'Place A') }
    let(:place_b) { create_place(places_b, name: 'Place B') }

    describe 'moving an owned record' do
      it 'rejects moving a record into a model in another project' do
        api_put "/places/#{place_a.id}", user: alice, params: { place: { project_model_id: places_b.id } }

        expect(response).to have_http_status(:unauthorized)
        expect(place_a.reload.project_model_id).to eq(places_a.id)
      end

      it 'allows moving a record between models in the same project' do
        other_places_a = create_project_model(project_a, name: 'More places')

        api_put "/places/#{place_a.id}", user: alice, params: { place: { project_model_id: other_places_a.id } }

        expect(response).to have_http_status(:ok)
        expect(place_a.reload.project_model_id).to eq(other_places_a.id)
      end

      it 'rolls back nested writes when the move is rejected' do
        geometry = PlaceGeometry.create!(place: place_a, geometry_json: { type: 'Point', coordinates: [1, 2] }.to_json)

        # Assigning a has_one without an id destroys the existing child immediately, before the second authorize.
        api_put "/places/#{place_a.id}", user: alice, params: {
          place: {
            project_model_id: places_b.id,
            place_geometry_attributes: { geometry_json: { type: 'Point', coordinates: [3, 4] }.to_json }
          }
        }

        expect(response).to have_http_status(:unauthorized)
        expect(PlaceGeometry.where(place_id: place_a.id).pluck(:id)).to eq([geometry.id])
      end

      it 'allows ordinary updates' do
        api_put "/places/#{place_a.id}", user: alice, params: { place: { user_defined: { note: 'hello' } } }

        expect(response).to have_http_status(:ok)
      end
    end

    describe 'moving a project model' do
      it 'rejects moving a model into another project' do
        api_put "/project_models/#{places_a.id}", user: alice, params: { project_model: { project_id: project_b.id } }

        expect(response).to have_http_status(:unauthorized)
        expect(places_a.reload.project_id).to eq(project_a.id)
      end

      it 'allows renaming a model' do
        api_put "/project_models/#{places_a.id}", user: alice, params: { project_model: { name: 'Renamed' } }

        expect(response).to have_http_status(:ok)
        expect(places_a.reload.name).to eq('Renamed')
      end

      it 'allows renaming a model with a stored relationship that points to another project' do
        stale = create_model_relationship(places_a, places_a)
        stale.update_columns(related_model_id: places_b.id)

        api_put "/project_models/#{places_a.id}", user: alice, params: { project_model: { name: 'Renamed' } }

        expect(response).to have_http_status(:ok)
        expect(places_a.reload.name).to eq('Renamed')
      end

      it 'allows renaming a model with an inverse relationship owned by a model in another project' do
        create_model_relationship(places_b, places_a)

        api_put "/project_models/#{places_a.id}", user: alice, params: { project_model: { name: 'Renamed' } }

        expect(response).to have_http_status(:ok)
      end

      it 'rejects moving a model whose relationships would then cross projects' do
        add_member(project_b, alice, role: UserProject::ROLE_OWNER)
        other_places_a = create_project_model(project_a, name: 'More places')
        create_model_relationship(places_a, other_places_a)

        api_put "/project_models/#{places_a.id}", user: alice, params: { project_model: { project_id: project_b.id } }

        expect(response).to have_http_status(:unauthorized)
        expect(places_a.reload.project_id).to eq(project_a.id)
      end

      it 'rejects a model relationship to a model in another project' do
        api_put "/project_models/#{places_a.id}", user: alice, params: {
          project_model: { project_model_relationships: [{ related_model_id: places_b.id, name: 'Sneaky' }] }
        }

        expect(response).to have_http_status(:unauthorized)
        expect(ProjectModelRelationship.where(related_model_id: places_b.id)).to be_empty
      end

      it 'rejects moving an existing model relationship to a model in another project' do
        relationship = create_model_relationship(places_a, places_a)

        api_put "/project_models/#{places_a.id}", user: alice, params: {
          project_model: { project_model_relationships: [{ id: relationship.id, related_model_id: places_b.id }] }
        }

        expect(response).to have_http_status(:unauthorized)
        expect(relationship.reload.related_model_id).to eq(places_a.id)
      end

      it 'allows a model relationship to a model in the same project' do
        other_places_a = create_project_model(project_a, name: 'More places')

        api_put "/project_models/#{places_a.id}", user: alice, params: {
          project_model: { project_model_relationships: [{ related_model_id: other_places_a.id, name: 'Nearby' }] }
        }

        expect(response).to have_http_status(:ok)
        expect(places_a.project_model_relationships.pluck(:related_model_id)).to eq([other_places_a.id])
      end

      it 'rejects a share that references an access granted to another project' do
        carol = create_user
        project_c = create_project(owner: carol, name: 'Project C')
        access_for_c = ProjectModelAccess.create!(project_model: places_b, project: project_c)

        api_put "/project_models/#{places_a.id}", user: alice, params: {
          project_model: { project_model_shares: [{ project_model_access_id: access_for_c.id }] }
        }

        expect(response).to have_http_status(:unauthorized)
        expect(places_a.project_model_shares).to be_empty
      end

      it 'allows a share that references an access granted to the same project' do
        access_for_a = ProjectModelAccess.create!(project_model: places_b, project: project_a)

        api_put "/project_models/#{places_a.id}", user: alice, params: {
          project_model: { project_model_shares: [{ project_model_access_id: access_for_a.id }] }
        }

        expect(response).to have_http_status(:ok)
        expect(places_a.project_model_shares.pluck(:project_model_access_id)).to eq([access_for_a.id])
      end
    end

    describe 'moving a membership' do
      it 'cannot be used to make yourself an owner of another project' do
        carol = create_user
        membership = add_member(project_a, carol)

        api_put "/user_projects/#{membership.id}", user: alice, params: {
          user_project: { project_id: project_b.id, user_id: alice.id, role: UserProject::ROLE_OWNER }
        }

        expect(UserProject.where(project: project_b, user: alice)).to be_empty
        expect(membership.reload.project_id).to eq(project_a.id)
      end

      it 'allows changing the role within the project' do
        carol = create_user
        membership = add_member(project_a, carol)

        api_put "/user_projects/#{membership.id}", user: alice, params: {
          user_project: { role: UserProject::ROLE_OWNER }
        }

        expect(response).to have_http_status(:ok)
        expect(membership.reload.role).to eq(UserProject::ROLE_OWNER)
      end
    end

    describe 'moving a web authority' do
      it 'rejects moving an authority into another project' do
        authority = WebAuthority.create!(project: project_a, source_type: 'wikidata')

        api_put "/web_authorities/#{authority.id}", user: alice, params: { web_authority: { project_id: project_b.id } }

        expect(response).to have_http_status(:unauthorized)
        expect(authority.reload.project_id).to eq(project_a.id)
      end
    end

    describe 'linking records' do
      let(:model_relationship) { create_model_relationship(places_a, places_a) }

      def relationship_params(related)
        {
          relationship: {
            project_model_relationship_id: model_relationship.id,
            primary_record_id: place_a.id,
            primary_record_type: Place.to_s,
            related_record_id: related.id,
            related_record_type: Place.to_s
          }
        }
      end

      it 'rejects linking to an unshared record in another project' do
        api_post '/relationships', user: alice, params: relationship_params(place_b)

        expect(response).to have_http_status(:unauthorized)
        expect(Relationship.where(related_record_id: place_b.id)).to be_empty
      end

      it 'allows linking to a record in the same project' do
        other_place_a = create_place(places_a, name: 'Other place A')

        api_post '/relationships', user: alice, params: relationship_params(other_place_a)

        expect(response).to have_http_status(:ok)
      end

      it 'allows linking to a record shared with the project' do
        share_model(places_b, with: places_a)

        api_post '/relationships', user: alice, params: relationship_params(place_b)

        expect(response).to have_http_status(:ok)
      end

      it 'rejects a record type that does not match the model relationship' do
        api_post '/relationships', user: alice, params: relationship_params(place_a).deep_merge(
          relationship: { related_record_type: Person.to_s }
        )

        expect(response).to have_http_status(:unauthorized)
      end

      it 'rejects changing an existing link to an unshared record in another project' do
        other_place_a = create_place(places_a, name: 'Other place A')
        relationship = Relationship.create!(relationship_params(other_place_a)[:relationship])

        api_put "/relationships/#{relationship.id}", user: alice, params: { relationship: { related_record_id: place_b.id } }

        expect(response).to have_http_status(:unauthorized)
        expect(relationship.reload.related_record_id).to eq(other_place_a.id)
      end

      it 'allows repairing a link whose record is no longer shared with the project' do
        access = share_model(places_b, with: places_a)
        relationship = Relationship.create!(relationship_params(place_b)[:relationship])
        access.project_model_shares.destroy_all
        access.destroy!

        other_place_a = create_place(places_a, name: 'Other place A')

        api_put "/relationships/#{relationship.id}", user: alice, params: { relationship: { related_record_id: other_place_a.id } }

        expect(response).to have_http_status(:ok)
        expect(relationship.reload.related_record_id).to eq(other_place_a.id)
      end

      it 'allows repairing a model whose stored relationship points to another project' do
        stale = create_model_relationship(places_a, places_a)
        stale.update_columns(related_model_id: places_b.id)

        api_put "/project_models/#{places_a.id}", user: alice, params: {
          project_model: { project_model_relationships: [{ id: stale.id, related_model_id: places_a.id }] }
        }

        expect(response).to have_http_status(:ok)
        expect(stale.reload.related_model_id).to eq(places_a.id)
      end

      it 'rejects linking to another project\'s record through a web identifier' do
        authority = WebAuthority.create!(project: project_a, source_type: 'wikidata')

        api_post '/web_identifiers', user: alice, params: {
          web_identifier: {
            web_authority_id: authority.id,
            identifiable_id: place_b.id,
            identifiable_type: Place.to_s,
            identifier: 'Q1'
          }
        }

        expect(response).to have_http_status(:unauthorized)
        expect(WebIdentifier.count).to eq(0)
      end
    end

    describe 'uploads' do
      it 'rejects uploading relationships into another project' do
        model_relationship = create_model_relationship(places_b, places_b)
        other_place_b = create_place(places_b, name: 'Other place B')

        api_post '/relationships/upload', user: alice, params: {
          relationships: { '0' => {
            project_model_relationship_id: model_relationship.id,
            primary_record_id: place_b.id,
            primary_record_type: Place.to_s,
            related_record_id: other_place_b.id,
            related_record_type: Place.to_s
          } }
        }

        expect(response).to have_http_status(:unauthorized)
        expect(Relationship.count).to eq(0)
      end

      it 'allows uploading relationships within the project' do
        model_relationship = create_model_relationship(places_a, places_a)
        other_place_a = create_place(places_a, name: 'Other place A')

        api_post '/relationships/upload', user: alice, params: {
          relationships: { '0' => {
            project_model_relationship_id: model_relationship.id,
            primary_record_id: place_a.id,
            primary_record_type: Place.to_s,
            related_record_id: other_place_a.id,
            related_record_type: Place.to_s
          } }
        }

        expect(response).to have_http_status(:ok)
        expect(Relationship.count).to eq(1)
      end

      it 'rejects uploading media into another project' do
        media_b = create_project_model(project_b, model_class: MediaContent, name: 'Media')

        api_post '/media_contents/upload', user: alice, params: {
          media_contents: { '0' => { project_model_id: media_b.id, name: 'Sneaky' } }
        }

        expect(response).to have_http_status(:unauthorized)
        expect(MediaContent.count).to eq(0)
      end
    end

    describe 'merging records' do
      it 'rejects merging records from another project' do
        place_b

        api_post '/places/merge', user: alice, params: {
          ids: [place_b.id],
          place: { project_model_id: places_a.id, place_names: [{ name: 'Merged', primary: true }] }
        }

        expect(response).to have_http_status(:unauthorized)
        expect(Place.exists?(place_b.id)).to be(true)
      end

      it 'rejects merging records from another project even for a member of both projects' do
        add_member(project_b, alice)
        place_b

        api_post '/places/merge', user: alice, params: {
          ids: [place_b.id],
          place: { project_model_id: places_a.id, place_names: [{ name: 'Merged', primary: true }] }
        }

        expect(response).to have_http_status(:unauthorized)
        expect(Place.exists?(place_b.id)).to be(true)
      end

      it 'rejects merging records from another model in the same project' do
        other_places_a = create_project_model(project_a, name: 'More places')
        other_place_a = create_place(other_places_a, name: 'Other place A')

        api_post '/places/merge', user: alice, params: {
          ids: [other_place_a.id],
          place: { project_model_id: places_a.id, place_names: [{ name: 'Merged', primary: true }] }
        }

        expect(response).to have_http_status(:unauthorized)
        expect(Place.exists?(other_place_a.id)).to be(true)
      end

      describe 'media content' do
        let(:media_a) { create_project_model(project_a, model_class: MediaContent, name: 'Media') }
        let(:media_b) { create_project_model(project_b, model_class: MediaContent, name: 'Media') }

        before do
          # Creating media uploads to IIIF Cloud; skip it.
          allow_any_instance_of(TripleEyeEffable::Cloud).to receive(:save_resource)
        end

        def create_media(project_model, resource_id:)
          media = MediaContent.create!(project_model: project_model, name: 'Media')
          TripleEyeEffable::ResourceDescription.create!(resourceable: media, resource_id: resource_id)
          media.reload
        end

        def merge_params(project_model, content_url)
          { project_model_id: project_model.id, name: 'Merged', content_type: 'image/jpeg', content_url: content_url }
        end

        it 'does not fetch the content URL before authorizing the merge' do
          merged = create_media(media_b, resource_id: 'b')
          expect_any_instance_of(MediaContentsController).not_to receive(:send_request)

          api_post '/media_contents/merge', user: alice, params: {
            ids: [merged.id],
            media_content: merge_params(media_a, 'http://169.254.169.254/latest/meta-data/')
          }

          expect(response).to have_http_status(:unauthorized)
        end

        it 'rejects a content URL that does not belong to a merged record' do
          merged = create_media(media_a, resource_id: 'a')
          expect_any_instance_of(MediaContentsController).not_to receive(:send_request)

          api_post '/media_contents/merge', user: alice, params: {
            ids: [merged.id],
            media_content: merge_params(media_a, 'http://169.254.169.254/latest/meta-data/')
          }

          expect(response).to have_http_status(:bad_request)
          expect(MediaContent.exists?(merged.id)).to be(true)
        end
      end

      it 'allows merging records in the same model' do
        other_place_a = create_place(places_a, name: 'Other place A')

        api_post '/places/merge', user: alice, params: {
          ids: [place_a.id, other_place_a.id],
          place: { project_model_id: places_a.id, place_names: [{ name: 'Merged', primary: true }] }
        }

        expect(response).to have_http_status(:ok)
        expect(Place.where(id: [place_a.id, other_place_a.id])).to be_empty
      end
    end
  end
end
