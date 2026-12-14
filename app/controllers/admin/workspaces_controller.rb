# frozen_string_literal: true

module Admin
  class WorkspacesController < Admin::ApplicationController
    before_action :set_workspace, only: %i[edit update]

    # GET /admin/workspaces
    def index
      @workspaces = Workspace.all.sort_by(&:workspace_code)
      # Lazily backfill names for workspaces connected before names
      # were tracked. Failures leave the name blank (the code is shown
      # instead) and never break the page.
      @workspaces.each(&:ensure_name)
    end

    # GET /admin/workspaces/1/edit
    def edit; end

    # PATCH/PUT /admin/workspaces/1
    def update
      if @workspace.update_attributes(workspace_params.to_h)
        redirect_to admin_workspaces_url, notice: 'Workspace was successfully updated.'
      else
        render :edit, status: :unprocessable_entity
      end
    end

    private

    def set_workspace
      @workspace = Workspace.find(params[:id])
    end

    # Only allow a list of trusted parameters through.
    # A blank token means "keep the current key", so it is dropped
    # to avoid accidentally clearing the stored OpenAI API key.
    def workspace_params
      permitted = params.require(:workspace).permit(:open_ai_access_token, :open_ai_model)
      permitted.delete(:open_ai_access_token) if permitted[:open_ai_access_token].blank?
      permitted
    end
  end
end
