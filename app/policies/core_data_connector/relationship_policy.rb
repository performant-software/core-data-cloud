module CoreDataConnector
  class RelationshipPolicy < BasePolicy
    attr_reader :current_user, :relationship, :project, :project_id

    def initialize(current_user, relationship)
      @current_user = current_user
      @relationship = relationship
      @project = relationship&.project
      @project_id = relationship&.project_id
    end

    # A user can create a relationship if they are an admin or a member of the owning project, and the related
    # records are available to the project.
    def create?
      return true if current_user.admin?

      !project.archived? && member? && valid_records?
    end

    # A user can create a relationship if they are an admin or a member of the owning project.
    def destroy?
      return true if current_user.admin?

      !project.archived? && member?
    end

    # A user can view a relationship if they are an admin or a member of the owning project.
    def show?
      return true if current_user.admin?

      !project.archived? && member?
    end

    # A user can update a relationship if they are an admin or a member of the owning project. This runs against the
    # stored record, so it does not check the related records: a relationship whose records are no longer available
    # to the project must still be editable so it can be repaired.
    def update?
      return true if current_user.admin?

      !project.archived? && member?
    end

    # Checked after the new attributes are assigned: the user must still be able to update the relationship, and the
    # related records must be available to the project.
    def update_target?
      return true if current_user.admin?

      update? && valid_records?
    end

    # Returns true if the current user has a `user_projects` record for the project that owns the current record.
    def member?
      current_user
        .user_projects
        .where(project_id: project_id)
        .exists?
    end

    # Returns true if the primary and related records match the models of the project_model_relationship, and are
    # owned by or shared with those models. This prevents linking to records from projects the user cannot access.
    def valid_records?
      project_model_relationship = relationship.project_model_relationship

      valid_record?(
        relationship.primary_record_type,
        relationship.primary_record_id,
        project_model_relationship.primary_model
      ) && valid_record?(
        relationship.related_record_type,
        relationship.related_record_id,
        project_model_relationship.related_model
      )
    end

    def permitted_attributes
      [ :project_model_relationship_id,
        :primary_record_id,
        :primary_record_type,
        :related_record_id,
        :related_record_type,
        :order,
        user_defined: {}
      ]
    end

    private

    # Returns true if the passed record type matches the project model's class, and the record is owned by or shared
    # with the project model.
    def valid_record?(record_type, record_id, project_model)
      return false if project_model.nil? || record_type != project_model.model_class

      record_type
        .constantize
        .all_records_by_project_model(project_model.id)
        .where(id: record_id)
        .exists?
    end

    class Scope < BaseScope
      def resolve
        return scope.all if current_user.admin?

        if scope.is_a?(Class)
          ownable_table = scope.arel_table
        elsif scope.is_a?(ActiveRecord::Relation)
          ownable_table = scope.klass.arel_table
        end

        scope
          .where(
            UserProject
              .joins(project: [project_models: :project_model_relationships])
              .where(ProjectModelRelationship.arel_table[:id].eq(ownable_table[:project_model_relationship_id]))
              .where(user_id: current_user.id)
              .where.not(project: { archived: true })
              .arel
              .exists
          )
      end
    end
  end
end