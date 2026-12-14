# frozen_string_literal: true

module Admin
  class ChatThreadsController < Admin::ApplicationController
    before_action :set_chat_thread, only: %i[show edit update destroy]

    # GET /admin/chat_threads or /admin/chat_threads.json
    def index
      @page = Page.new(ChatThread.newest_first, params[:page])
      # Load and backfill each workspace once, not once per thread.
      workspaces = @page.records.map(&:team_code).uniq.filter_map { Workspace.find_by_id(_1) }.index_by(&:id)
      workspaces.each_value(&:ensure_name)
      @page.records.each { |thread| thread.workspace = workspaces[thread.team_code] }
    end

    # GET /admin/chat_threads/1 or /admin/chat_threads/1.json
    def show
      @chat_thread.workspace&.ensure_name
    end

    # GET /admin/chat_threads/new
    def new
      @chat_thread = ChatThread.new
    end

    # GET /admin/chat_threads/1/edit
    def edit; end

    # POST /admin/chat_threads or /admin/chat_threads.json
    def create
      @chat_thread = ChatThread.new(chat_thread_params.to_h)

      respond_to do |format|
        if @chat_thread.save
          format.html do
            redirect_to admin_chat_thread_url(@chat_thread), notice: 'Chat thread was successfully created.'
          end
          format.json { render :show, status: :created, location: @chat_thread }
        else
          format.html { render :new, status: :unprocessable_entity }
          format.json { render json: @chat_thread.errors, status: :unprocessable_entity }
        end
      end
    end

    # PATCH/PUT /admin/chat_threads/1 or /admin/chat_threads/1.json
    def update
      respond_to do |format|
        if @chat_thread.update_attributes(chat_thread_params.except(:message_code, :role).to_h)
          format.html do
            redirect_to admin_chat_thread_url(@chat_thread), notice: 'Chat thread was successfully updated.'
          end
          format.json { render :show, status: :ok, location: @chat_thread }
        else
          format.html { render :edit, status: :unprocessable_entity }
          format.json { render json: @chat_thread.errors, status: :unprocessable_entity }
        end
      end
    end

    # DELETE /admin/chat_threads/1 or /admin/chat_threads/1.json
    def destroy
      @chat_thread.destroy

      respond_to do |format|
        format.html { redirect_to admin_chat_threads_url, notice: 'Chat thread was successfully destroyed.' }
        format.json { head :no_content }
      end
    end

    private

    # DynamoDB cannot sort a table, so the threads are sorted in memory and
    # cut into pages here. There are few enough of them for that.
    class Page
      SIZE = 15

      attr_reader :records

      def initialize(all, param)
        @number = [param.to_i, 1].max
        @records = all.slice((@number - 1) * SIZE, SIZE) || []
        @last = all.size <= @number * SIZE
      end

      def last? = @last
      def next_param = @number + 1
    end

    # Use callbacks to share common setup or constraints between actions.
    def set_chat_thread
      @chat_thread = ChatThread.find(params[:id])
    end

    # Only allow a list of trusted parameters through.
    def chat_thread_params
      params.require(:chat_thread).permit(:message_code, :ts_code, :message, :role, :team_code, :channel_code)
    end
  end
end
