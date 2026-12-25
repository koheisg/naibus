# frozen_string_literal: true

class SlackController < ApplicationController
  skip_before_action :verify_authenticity_token
  before_action :verify_slack_signature, only: :endpoint

  def endpoint
    if params[:type] == 'url_verification'
      render json: { challenge: params[:challenge] }, status: 200
    elsif params.dig('event', 'type') == 'app_mention'
      workspace = Workspace.find(params[:team_id])
      thread = ChatThread.new(message_code: params[:event][:client_msg_id] || "ts-#{params['event']['ts']}",
                              role: :user,
                              team_code: params[:team_id],
                              channel_code: params.dig('event', 'channel'),
                              ts_code: params['event']['thread_ts'] || params['event']['ts'],
                              message: params['event']['text'].to_s.gsub(/<@.*?>/, '').strip,
                              images: SlackImage.from_slack_files(params.dig('event', 'files')&.map(&:to_unsafe_h)))
      SlackAppMentionJob.perform_later(workspace, thread) if save_once(thread)
      render json: '', status: 200
    elsif params.dig('event', 'type') == 'reaction_added' && params.dig('event', 'reaction') == 'naibus'
      team_id = params.dig('authorizations', 0, 'team_id') || params[:team_id]
      workspace = Workspace.find(team_id)
      SlackRetriveConversationJob.perform_later(workspace,
                                                params['event']['item']['channel'],
                                                params['event']['item']['ts'])
      render json: '', status: 200
    else
      render json: '', status: 200
    end
  end

  def auth_callback
    if params[:error]
      flash[:error] = "Slackアプリのインストールに失敗しました。[#{params[:error]}]"
      return redirect_to root_path
    end

    client = Slack::Web::Client.new
    res = client.oauth_v2_access(
      client_id: ENV['SLACK_CLIENT_ID'],
      client_secret: ENV['SLACK_CLIENT_SECRET'],
      code: params[:code],
      redirect_uri: ENV['SLACK_REDIRECT_URI']
    )
    if res['ok']
      access_token = res['access_token']
      workspace_id = res['team']['id']
      workspace = Workspace.find_by_id(workspace_id)
      if workspace
        workspace.update_attributes!(access_token:)
      else
        workspace = Workspace.create!(workspace_code: workspace_id,
                                      access_token:)
      end
      workspace.fetch_name_from_slack
      user = { workspace_code: workspace.workspace_code, slack_user_id: res['authed_user']['id'] }
      User.where(user).first || User.create!(user)
      session[:workspace_id] = workspace.id
      redirect_to edit_workspace_path
    else
      flash[:error] = 'Slackアプリのインストールに失敗しました。'
      redirect_to root_path
    end
  end

  private

  # Slack retries an event it thinks was not received. The key of the user's
  # message makes the second save fail, so the event is answered once.
  def save_once(thread)
    thread.save
  rescue Dynamoid::Errors::RecordNotUnique
    false
  end

  # Rejects requests that were not signed by Slack.
  # https://api.slack.com/authentication/verifying-requests-from-slack
  def verify_slack_signature
    # An empty secret would accept signatures made with an empty key, so treat it as missing.
    raise Slack::Events::Request::MissingSigningSecret if Slack::Events.config.signing_secret.blank?

    Slack::Events::Request.new(request).verify!
  rescue Slack::Events::Request::TimestampExpired, Slack::Events::Request::InvalidSignature => e
    Rails.logger.warn("Rejected Slack request: #{e.class}")
    Sentry.logger.warn('Rejected Slack request', reason: e.class.name)
    head :unauthorized
  end
end
