module CoreDataConnector
  class ProjectModelPolicy < BasePolicy
    attr_reader :current_user, :project_model, :project

    def initialize(current_user, project_model)
      @current_user = current_user
      @project_model = project_model
      @project = project_model&.project
    end

    # A user can create project models if they are the owner of the project.
    def create?
      return true if current_user.admin?

      !project.archived? && owner? && valid_associations?
    end

    # A user can delete project models if they are the owner of the project and the model is not shared with
    # another project.
    def destroy?
      return true if current_user.admin?

      !project.archived? && owner? && !shared?
    end

    # A user can view project models if they are a member of the project.
    def show?
      return true if current_user.admin?

      !project.archived? && member?
    end

    # A user can update project models if they are the owner of the project. This runs against the stored record, so
    # it does not check associations: a model with an invalid relationship or share must still be editable so it can
    # be repaired.
    def update?
      return true if current_user.admin?

      !project.archived? && owner?
    end

    # Checked after the new attributes are assigned: the user must still be able to update the model, and its
    # relationships and shares must stay within the project.
    def update_target?
      return true if current_user.admin?

      update? && valid_associations?
    end

    def permitted_attributes
      [:project_id, :name, :model_class, :slug, :allow_identifiers, :order, *ProjectModel.permitted_params,
       project_model_relationships_attributes: [:id, :primary_model_id, :related_model_id, :name, :multiple, :slug,
                                                :allow_inverse, :inverse_name, :inverse_multiple, :order, :_destroy,
                                                *ProjectModelRelationship.permitted_params],
       inverse_project_model_relationships_attributes: [:id, :primary_model_id, :related_model_id, :name, :multiple, :slug,
                                                :allow_inverse, :inverse_name, :inverse_multiple, :order, :_destroy,
                                                *ProjectModelRelationship.permitted_params],
       project_model_accesses_attributes: [:id, :project_id, :_destroy],
       project_model_shares_attributes: [:id, :project_model_access_id, :_destroy]
      ]
    end

    private

    # Returns true if the model's new or changed relationships only reference models in the same project, and its new
    # or changed shares only reference accesses granted to the same project. Rows whose references are not being set
    # are skipped, so a stored row that is no longer valid (or an inverse relationship owned by another model) does
    # not block unrelated edits. If the model is moving to another project, every row is checked, since all of them
    # are being moved with it.
    def valid_associations?
      check_all = project_model.will_save_change_to_project_id?

      relationships = [
        *project_model.project_model_relationships,
        *project_model.inverse_project_model_relationships
      ].reject(&:marked_for_destruction?).select do |relationship|
        check_all ||
          relationship.new_record? ||
          relationship.will_save_change_to_primary_model_id? ||
          relationship.will_save_change_to_related_model_id?
      end

      shares = project_model
                 .project_model_shares
                 .reject(&:marked_for_destruction?)
                 .select { |share| check_all || share.new_record? || share.will_save_change_to_project_model_access_id? }

      relationships.all? { |r| same_project?(r.primary_model_id) && same_project?(r.related_model_id) } &&
        shares.all? { |share| valid_share?(share) }
    end

    # Returns true if the passed project_model_id belongs to the current model's project. A nil ID or the current
    # model's own ID refers to the current model (nested records on a new model do not have the ID yet).
    def same_project?(project_model_id)
      return true if project_model_id.nil? || project_model_id == project_model.id

      ProjectModel
        .where(id: project_model_id, project_id: project_model.project_id)
        .exists?
    end

    # Returns true if the passed share references an access granted to the current model's project, for a model
    # of the same class.
    def valid_share?(share)
      ProjectModelAccess
        .joins(:project_model)
        .where(id: share.project_model_access_id, project_id: project_model.project_id)
        .where(core_data_connector_project_models: { model_class: project_model.model_class })
        .exists?
    end

    # Returns true if the current user has a `user_projects` record for the model's project.
    def member?
      current_user
        .user_projects
        .where(project_id: project_model.project_id)
        .exists?
    end

    # Returns true if the current user has an owner `user_projects` record for the model's project.
    def owner?
      current_user
        .user_projects
        .where(project_id: project_model.project_id)
        .where(role: UserProject::ROLE_OWNER)
        .exists?
    end

    # Returns true if the current project_model is shared with other projects.
    def shared?
      project_model.project_model_accesses.any?
    end

    # A user can view project models for any project of which they are a member.
    class Scope < BaseScope
      def resolve
        return scope.all if current_user.admin?

        scope.where(
          UserProject
            .joins(:project)
            .where(UserProject.arel_table[:project_id].eq(ProjectModel.arel_table[:project_id]))
            .where(user_id: current_user.id)
            .where.not(project: { archived: true })
            .arel
            .exists
        )
      end
    end
  end
end