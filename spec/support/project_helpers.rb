# Builders for the records the permission specs need.
module ProjectHelpers
  include CoreDataConnector

  def create_user(role: User::ROLE_MEMBER)
    # Setting last_sign_in_at keeps the User and UserProject callbacks from sending invitations.
    User.create!(
      name: 'Test User',
      email: "user-#{SecureRandom.hex(6)}@example.com",
      role: role,
      last_sign_in_at: Time.now.utc,
      skip_invitation: true
    )
  end

  def create_project(owner:, name: 'Project')
    project = Project.create!(name: name)
    UserProject.create!(project: project, user: owner, role: UserProject::ROLE_OWNER)
    project
  end

  def add_member(project, user, role: UserProject::ROLE_EDITOR)
    UserProject.create!(project: project, user: user, role: role)
  end

  def create_project_model(project, model_class: Place, name: 'Places')
    ProjectModel.create!(project: project, model_class: model_class.to_s, name: name)
  end

  def create_place(project_model, name: 'Place')
    Place.create!(project_model: project_model, place_names_attributes: [{ name: name, primary: true }])
  end

  def create_model_relationship(primary_model, related_model, name: 'Related')
    ProjectModelRelationship.create!(primary_model: primary_model, related_model: related_model, name: name)
  end

  # Shares the passed project_model with the target project, and attaches the share to the target project_model.
  def share_model(project_model, with:)
    access = ProjectModelAccess.create!(project_model: project_model, project: with.project)
    ProjectModelShare.create!(project_model_access: access, project_model: with)
    access
  end
end
