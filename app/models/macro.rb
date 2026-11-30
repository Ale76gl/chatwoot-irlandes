# == Schema Information
#
# Table name: macros
#
#  id            :bigint           not null, primary key
#  actions       :jsonb            not null
#  name          :string           not null
#  visibility    :integer          default("personal")
#  created_at    :datetime         not null
#  updated_at    :datetime         not null
#  account_id    :bigint           not null
#  created_by_id :bigint
#  updated_by_id :bigint
#
# Indexes
#
#  index_macros_on_account_id  (account_id)
#
class Macro < ApplicationRecord
  include Rails.application.routes.url_helpers

  belongs_to :account
  belongs_to :created_by,
             class_name: :User, optional: true, inverse_of: :macros
  belongs_to :updated_by,
             class_name: :User, optional: true
  has_many_attached :files
  belongs_to :irlandes_macro_group, optional: true
  validate :irlandes_macro_group_account_matches

  enum visibility: { personal: 0, global: 1 }

  validate :json_actions_format
  validate :irlandes_interactive_actions_format

  ACTIONS_ATTRS = %w[send_message add_label assign_team assign_agent mute_conversation change_status remove_label remove_assigned_agent
                     remove_assigned_team resolve_conversation snooze_conversation change_priority send_email_transcript
                     send_attachment send_interactive_message add_private_note send_webhook_event].freeze

  def set_visibility(user, params)
    self.visibility = params[:visibility]
    self.visibility = :personal if user.agent?
  end

  def self.with_visibility(user, _params)
    records = Current.account.macros.global
    records = records.or(personal.where(created_by_id: user.id, account_id: Current.account.id))
    records.order(:id)
  end

  def self.current_page(params)
    params[:page] || 1
  end

  def file_base_data
    files.map do |file|
      {
        id: file.id,
        macro_id: id,
        file_type: file.content_type,
        account_id: account_id,
        file_url: url_for(file),
        blob_id: file.blob_id,
        filename: file.filename.to_s
      }
    end
  end

  def irlandes_macro_group_account_matches
    return if irlandes_macro_group_id.blank?
    unless irlandes_macro_group&.account_id == account_id
      errors.add(:irlandes_macro_group, 'debe pertenecer a esta cuenta')
    end
  end

  private

  def irlandes_interactive_actions_format
    actions.each do |action|
      next unless action['action_name'] == 'send_interactive_message'

      parameters = action['action_params']
      unless parameters.is_a?(Array) && parameters.size == 1 && parameters.first.is_a?(String)
        errors.add(:actions, 'Interactive macro payload must be a single JSON value')
        next
      end
      begin
        Macros::IrlandesInteractivePayload.new(parameters.first)
      rescue ArgumentError
        errors.add(:actions, 'Interactive WhatsApp message is invalid')
      end
    end
  end

  def json_actions_format
    return if actions.blank?

    attributes = actions.map { |obj, _| obj['action_name'] }
    actions = attributes - ACTIONS_ATTRS

    errors.add(:actions, "Macro execution actions #{actions.join(',')} not supported.") if actions.any?
  end
end

Macro.include_mod_with('Audit::Macro')
