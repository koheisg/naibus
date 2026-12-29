# frozen_string_literal: true

# One Slack message, from the user or from naibus. The key (message_code,
# role) is unique, so saving the same Slack event twice fails instead of
# answering it twice.
class ChatThread
  include Dynamoid::Document
  include DynamoidIdentity

  ROLES = %w[user assistant].freeze
  ID_SEPARATOR = ':'

  table name: :chat_threads, key: :message_code
  range :role, :string
  field :ts_code
  field :message
  field :team_code
  field :channel_code
  # Attached images, as SlackImage.from_slack_files returns them.
  field :images, :raw
  # What the images show, written by OpenAI the first time a later reply in
  # the thread needs it. Later replies send this instead of the images.
  field :image_description
  global_secondary_index name: :ts_code_index, hash_key: :ts_code, range_key: :created_at,
                         projected_attributes: :all

  validates :message_code, presence: true
  validates :role, inclusion: { in: ROLES }

  # Same shape as the enum this replaced, for the select box.
  def self.roles
    ROLES.index_by(&:itself)
  end

  # The id is "<role>:<message_code>": the role never contains the separator.
  def self.find(*ids, **options)
    id = ids.first
    return super unless ids.one? && options.empty? && id.is_a?(String) && id.include?(ID_SEPARATOR)

    role, message_code = id.split(ID_SEPARATOR, 2)
    super(message_code, range_key: role)
  end

  def self.user = where(role: 'user')
  def self.assistant = where(role: 'assistant')

  # The messages of one Slack thread, oldest first.
  def self.in_thread(ts_code)
    where(ts_code:).to_a.sort_by(&:created_at)
  end

  def self.find_in_thread(team_code, ts_code)
    in_thread(ts_code).find { |thread| thread.team_code == team_code }
  end

  def self.newest_first
    all.to_a.sort_by(&:created_at).reverse
  end

  def id
    "#{role}#{ID_SEPARATOR}#{message_code}" if message_code.present? && role.present?
  end

  def role=(value)
    super(value&.to_s)
  end

  def user? = role == 'user'
  def assistant? = role == 'assistant'

  attr_writer :workspace

  def workspace
    return @workspace if defined?(@workspace)

    @workspace = Workspace.find_by_id(team_code)
  end
end
