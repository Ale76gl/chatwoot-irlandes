# Irlandés extension: a macro belongs to zero or one folder; execution is unchanged.
class IrlandesMacroGroup < ApplicationRecord
  belongs_to :account
  has_many :macros, dependent: :nullify, inverse_of: :irlandes_macro_group

  validates :name, presence: true, length: { maximum: 60 }
  validates :position, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validate :unique_name_in_account

  before_validation :normalize_name

  private

  def normalize_name
    self.name = name.to_s.strip.gsub(/\s+/, ' ')
  end

  def unique_name_in_account
    return if name.blank? || account_id.blank?

    if self.class.where(account_id: account_id).where('lower(name) = lower(?)', name).where.not(id: id).exists?
      errors.add(:name, 'ya existe en este espacio de trabajo')
    end
  end
end
